#!/usr/bin/env bash
# tests/bf16_arm_2878_test.sh -- #2878 (FEAT_BF16) auf AArch64.
#   853 bf_dot(acc, a, b)    BFDOT   4 x f32 += 2 Paare bf16*bf16 je Lane
#   854 bf_mmla(acc, a, b)   BFMMLA  2x2 f32 += a(2x4) . b(2x4)^T
#   855 bf_cvtn(dst, src)    BFCVTN  4 x f32 -> 4 x bf16 (Rundung nach gerade)
#   856 bf_cvt(x)            BFCVT   ein f32-Bitmuster -> bf16 (Ergebnis int)
#
# Gemessen unter qemu-aarch64 -cpu max (FEAT_BF16 wird dort ausgefuehrt, Wert
# belegt es): der WERT gegen eine Python-Rechnung. Die Eingaben der Skalarprodukte
# sind ganzzahlige bzw. halbzahlige bf16-Werte, damit jede Teilsumme exakt ist
# und die Erwartung nicht von der Summationsreihenfolge abhaengt. Die Rundung von
# BFCVT/BFCVTN wird NICHT geschont: 300 Zufallsbitmuster plus Gleichstandsfaelle
# (Mantisse 0x8000, gerade und ungerade) plus Denormale, und die Erwartung rechnet
# round-to-nearest-even selbst nach. NaN ist ausgenommen (Nutzlast-Konvention).
# BEIDSEITIG am Erzeugnis (#1823): die vier Befehle stehen nur mit Zusage drin;
# ohne Zusage bricht der Aufruf laut mit rc 1 ab. x86-64 bricht laut ab.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
. "$(dirname "$0")/lib/qemu.sh"   # #2048
if [ -z "$QEMU_ARM64" ]; then echo "FAIL qemu-aarch64 fehlt: ohne Ausfuehrung keine Wirkung"; exit 1; fi

python3 -I - "$TMP" <<'PY'
import random, struct, sys, os
T = sys.argv[1]
rnd = random.Random(2878)
def f2b(f): return struct.unpack('<I', struct.pack('<f', f))[0]
def b2f(b): return struct.unpack('<f', struct.pack('<I', b))[0]
def rne16(bits):
    # f32-Bitmuster -> bf16 nach round-to-nearest-even (Gleichstand zur geraden Mantisse)
    lsb = (bits >> 16) & 1
    return ((bits + 0x7FFF + lsb) & 0xFFFFFFFF) >> 16
def bf16_of_int(v):  # ganzzahlig/halbzahlig, exakt in bf16 (wenige Bits)
    return rne16(f2b(float(v)))
def bf_val(h): return b2f(h << 16)
L = ["import std.alloc;", "fn main(): int64 {",
     "  var acc: int64 := alloc(16);", "  var a: int64 := alloc(16);", "  var b: int64 := alloc(16);",
     "  var d: int64 := alloc(8);", "  var src: int64 := alloc(16);", "  var k: int64 := 0;", "  var t: int64 := 0;"]
exp = []
def put16(addr, h):
    return ["  poke8(%s, %d); poke8(%s + 1, %d);" % (addr, h & 255, addr, (h >> 8) & 255)]
def pr4(addr):
    return ["  k := 0; while (k < 16) { PrintLn(peek32(%s + k)); k += 4; }" % addr]
# --- bf_dot und bf_mmla: ganzzahlige bf16-Eingaben, Akkumulator ganzzahlig
for trial in range(12):
    accv = [rnd.randint(-500, 500) for _ in range(4)]
    av = [rnd.choice([rnd.randint(-8, 8), rnd.randint(-16, 16) / 2]) for _ in range(8)]
    bv = [rnd.choice([rnd.randint(-8, 8), rnd.randint(-16, 16) / 2]) for _ in range(8)]
    ah = [bf16_of_int(v) for v in av]; bh = [bf16_of_int(v) for v in bv]
    for name, fn in (("bf_dot", 0), ("bf_mmla", 1)):
        L += ["  poke32(acc, %d); poke32(acc + 4, %d); poke32(acc + 8, %d); poke32(acc + 12, %d);" % tuple(f2b(float(x)) & 0xFFFFFFFF for x in accv)]
        for i, h in enumerate(ah): L += put16("a + %d" % (2*i), h)
        for i, h in enumerate(bh): L += put16("b + %d" % (2*i), h)
        L += ["  %s(acc, a, b);" % name] + pr4("acc")
        if fn == 0:
            for i in range(4):
                tot = accv[i] + bf_val(ah[2*i]) * bf_val(bh[2*i]) + bf_val(ah[2*i+1]) * bf_val(bh[2*i+1])
                exp.append(str(struct.unpack('<i', struct.pack('<f', float(tot)))[0]))   # Rundung auf f32, einmal
        else:
            for i in range(2):
                for j in range(2):
                    tot = accv[2*i+j]
                    for kk in range(4):
                        tot += bf_val(ah[i*4+kk]) * bf_val(bh[j*4+kk])
                    exp.append(str(struct.unpack('<i', struct.pack('<f', float(tot)))[0]))
# --- bf_cvtn und bf_cvt: Rundung
vals = []
for _ in range(300):
    while True:
        bits = rnd.getrandbits(32)
        if (bits & 0x7F800000) != 0x7F800000: break   # kein NaN/Inf
    vals.append(bits)
vals += [0x3F808000, 0x3F818000, 0x3F807FFF, 0x3F808001, 0x00000001, 0x007FFFFF, 0x80000001, 0x3F7F8000, 0x00000000, 0x80000000]
for g in range(0, len(vals), 4):
    grp = vals[g:g+4]
    if len(grp) < 4: grp += [0x3F800000] * (4 - len(grp))
    L += ["  poke32(src, %d); poke32(src + 4, %d); poke32(src + 8, %d); poke32(src + 12, %d);" % tuple(grp)]
    L += ["  bf_cvtn(d, src);"] + ["  k := 0; while (k < 8) { PrintLn(peek8(d + k)); k += 1; }"]
    for x in grp:
        h = rne16(x)
        exp += [str(h & 255), str((h >> 8) & 255)]
for x in vals[:120]:
    L += ["  t := bf_cvt(%d);" % x, "  PrintLn(t);"]
    exp.append(str(rne16(x)))
L += ["  return 0;", "}"]
open(os.path.join(T, "bf.lyx"), "w").write("\n".join(L) + "\n")
open(os.path.join(T, "exp.txt"), "w").write("\n".join(exp) + "\n")
PY
if [ $? -ne 0 ]; then no "Python-Erwartung"; echo "Ergebnis: $PASS PASS, $FAIL FAIL"; exit 1; fi
build() { local n=$1; shift; ( cd "$ROOT" && timeout 600 "$LYXC" "$@" --std-path="$ROOT" "$TMP/bf.lyx" -o "$TMP/$n" ) >"$TMP/$n.log" 2>&1; }
cnt() { python3 -I -c "
import struct,sys
b=open(sys.argv[1],'rb').read(); w=[struct.unpack('<I',b[i:i+4])[0] for i in range(0,len(b)-3,4)]
pats={'bfdot':(0xFFE0FC00,0x6E40FC00),'bfmmla':(0xFFE0FC00,0x6E40EC00),'bfcvtn':(0xFFFFFC00,0x0EA16800),'bfcvt':(0xFFFFFC00,0x1E634000)}
m,v=pats[sys.argv[2]]
print(sum((x&m)==v for x in w))" "$1" "$2"; }

if build hw --target=arm64 --target-cpu=+bf16; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/hw" > "$TMP/hw.out" 2>&1 ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/hw.out" "$TMP/exp.txt"; then ok "BFDOT/BFMMLA/BFCVTN/BFCVT unter qemu: Werte gegen Python (Rundung nach gerade, $(wc -l < "$TMP/exp.txt") Werte)"; else no "BF16-Werte weichen ab (rc=$rc)"; diff "$TMP/hw.out" "$TMP/exp.txt" | head -6; fi
  a=$(cnt "$TMP/hw" bfdot); b=$(cnt "$TMP/hw" bfmmla); c=$(cnt "$TMP/hw" bfcvtn); d=$(cnt "$TMP/hw" bfcvt)
  if [ "$a" -ge 1 ] && [ "$b" -ge 1 ] && [ "$c" -ge 1 ] && [ "$d" -ge 1 ]; then ok "Erzeugnis mit Zusage: BFDOT $a, BFMMLA $b, BFCVTN $c, BFCVT $d"; else no "Erzeugnis mit Zusage: BFDOT $a, BFMMLA $b, BFCVTN $c, BFCVT $d"; fi
else no "arm64 +bf16 uebersetzt nicht"; sed -n 1,3p "$TMP/hw.log"; fi

if build nz --target=arm64; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/nz" >/dev/null 2>&1 ); rc=$?
  a=$(cnt "$TMP/nz" bfdot); d=$(cnt "$TMP/nz" bfcvt)
  if [ "$rc" -eq 1 ] && [ "$a" -eq 0 ] && [ "$d" -eq 0 ]; then ok "ohne Zusage: Aufruf bricht laut mit rc 1 ab, keine BF16-Befehle im Erzeugnis"; else no "ohne Zusage: rc=$rc, BFDOT $a, BFCVT $d"; fi
else no "arm64 ohne Zusage uebersetzt nicht"; fi

if build x86; then
  ( ulimit -c 0; "$TMP/x86" >"$TMP/x86.out" 2>&1 ); rc=$?
  if [ "$rc" -ne 0 ] && grep -q 'nur auf AArch64' "$TMP/x86.out"; then ok "x86-64: Aufruf bricht laut ab (rc=$rc)"; else no "x86-64: kein lauter Abbruch (rc=$rc)"; fi
else no "x86-64 uebersetzt das Testprogramm nicht"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
