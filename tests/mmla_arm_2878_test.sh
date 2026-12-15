#!/usr/bin/env bash
# tests/mmla_arm_2878_test.sh -- #2878: I8MM-Matrixprodukt auf AArch64.
#   850 mmla_s8(acc, a, b)   SMMLA  s8*s8  (+i8mm)
#   851 mmla_u8(acc, a, b)   UMMLA  u8*u8  (+i8mm)
#   852 mmla_us8(acc, a, b)  USMMLA u8*s8  (+i8mm; a vorzeichenlos, b vorzeichenbehaftet)
# acc = 2x2 int32 zeilenweise (16 Byte), a und b je 2x8 Bytes zeilenweise.
# Rechnung je Feld (i,j):  acc[i][j] += sum_k a[i][k] * b[j][k]
# (b ist SPALTENWEISE gelesen -- das "transponierte" Operand des Befehls).
#
# Gemessen: WERT je Feld gegen eine Python-Rechnung ueber Zufalls- und Randwerte
# (0x80, 0xFF, 127, -128) unter qemu-aarch64 -cpu max, mit Vertauschungsfall
# (Vorzeichen der Operanden muss den Wert aendern); BEIDSEITIG am Erzeugnis
# (#1823): die drei Befehle stehen nur mit Zusage im Erzeugnis; ohne Zusage
# bricht der Aufruf laut mit rc 1 ab; auf x86-64 bricht er ebenso laut ab.
# Kodierungen gegen aarch64-linux-gnu-as gegengerechnet.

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
import random, sys, os
T = sys.argv[1]
rnd = random.Random(2878)
def s8(v): return v - 256 if v >= 128 else v
edge = [0, 1, 127, 128, 255, 0x80, 0x7f, 0xff]
cases = []
for name in ("mmla_s8", "mmla_u8", "mmla_us8"):
    for _ in range(6):
        a = [rnd.choice(edge) if rnd.random() < 0.3 else rnd.getrandbits(8) for _ in range(16)]
        b = [rnd.choice(edge) if rnd.random() < 0.3 else rnd.getrandbits(8) for _ in range(16)]
        acc = [rnd.randint(-1000000, 1000000) for _ in range(4)]
        cases.append((name, acc, a, b))
# Vertauschungsfall: gleiche Daten, Operanden getauscht -- Ergebnis muss sich unterscheiden.
swap_a = [0x80, 0xff, 1, 2, 3, 4, 5, 0x7f, 0x80, 0xff, 9, 8, 7, 6, 5, 4]
swap_b = [0xff, 0x80, 1, 1, 1, 1, 1, 1, 0x7f, 0x80, 2, 2, 2, 2, 2, 2]
L = []
L.append("import std.alloc;")
L.append("fn main(): int64 {")
L.append("  var acc: int64 := alloc(16);")
L.append("  var a: int64 := alloc(16);")
L.append("  var b: int64 := alloc(16);")
L.append("  var k: int64 := 0;")
L.append("  var r: int64 := 0;")
exp = []
def emit_case(name, acc, a, b):
    L.append("  poke32(acc, %d); poke32(acc + 4, %d); poke32(acc + 8, %d); poke32(acc + 12, %d);"
             % tuple(x & 0xFFFFFFFF for x in acc))
    for i, x in enumerate(a): L.append("  poke8(a + %d, %d);" % (i, x))
    for i, x in enumerate(b): L.append("  poke8(b + %d, %d);" % (i, x))
    L.append("  %s(acc, a, b);" % name)
    L.append("  k := 0;")
    L.append("  while (k < 16) { r := peek32(acc + k); PrintLn(r); k += 4; }")
    for i in range(2):
        for j in range(2):
            tot = acc[2*i + j]
            for kk in range(8):
                x = a[8*i + kk]; y = b[8*j + kk]
                if name == "mmla_s8":    tot += s8(x) * s8(y)
                elif name == "mmla_u8":  tot += x * y
                else:                    tot += x * s8(y)
            exp.append(((tot + 2**31) % 2**32) - 2**31)   # Akkumulator ist int32 im Speicher
for (name, acc, a, b) in cases:
    emit_case(name, acc, a, b)
for name in ("mmla_s8", "mmla_u8", "mmla_us8"):
    emit_case(name, [0, 0, 0, 0], swap_a, swap_b)
L.append("  return 0;")
L.append("}")
open(os.path.join(T, "mmla.lyx"), "w").write("\n".join(L) + "\n")
open(os.path.join(T, "exp.txt"), "w").write("\n".join(str(v) for v in exp) + "\n")
# Vertauschungsfall: USMMLA(a,b) != USMMLA(b,a), sonst waere die Vorzeichenform egal.
def us(x, y):
    t=[0,0,0,0]
    for i in range(2):
        for j in range(2):
            t[2*i+j] = sum(x[8*i+kk] * s8(y[8*j+kk]) for kk in range(8))
    return t
# Vorbedingung des Vertauschungsfalls: ohne Unterschied sagte der Test nichts ueber das Vorzeichen.
assert us(swap_a, swap_b) != us(swap_b, swap_a)
PY
build() { local n=$1; shift; ( cd "$ROOT" && timeout 600 "$LYXC" "$@" --std-path="$ROOT" "$TMP/mmla.lyx" -o "$TMP/$n" ) >"$TMP/$n.log" 2>&1; }
cnt() { python3 -I -c "
import struct,sys
b=open(sys.argv[1],'rb').read(); w=[struct.unpack('<I',b[i:i+4])[0] for i in range(0,len(b)-3,4)]
pats={'smmla':0x4E80A400,'ummla':0x6E80A400,'usmmla':0x4E80AC00}
print(sum((x&0xFFE0FC00)==pats[sys.argv[2]] for x in w))" "$1" "$2"; }
if build hw --target=arm64 --target-cpu=+i8mm; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/hw" > "$TMP/hw.out" ); rc=$?
  n=$(wc -l < "$TMP/exp.txt")
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/hw.out" "$TMP/exp.txt"; then ok "SMMLA/UMMLA/USMMLA unter qemu: alle $((n/4)) Matrizen gegen Python-Rechnung (Randwerte 0x80/0xFF eingeschlossen)"; else no "Felder weichen ab (rc=$rc)"; diff "$TMP/hw.out" "$TMP/exp.txt" | head -4; fi
  s=$(cnt "$TMP/hw" smmla); u=$(cnt "$TMP/hw" ummla); us=$(cnt "$TMP/hw" usmmla)
  if [ "$s" -ge 1 ] && [ "$u" -ge 1 ] && [ "$us" -ge 1 ]; then ok "Erzeugnis mit Zusage: SMMLA $s, UMMLA $u, USMMLA $us"; else no "Erzeugnis mit Zusage ohne alle drei Befehle (SMMLA $s, UMMLA $u, USMMLA $us)"; fi
else no "arm64 mit Zusage uebersetzt nicht"; sed -n 1,3p "$TMP/hw.log"; fi

if build nozusage --target=arm64; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/nozusage" >/dev/null 2>&1 ); rc=$?
  s=$(cnt "$TMP/nozusage" smmla); u=$(cnt "$TMP/nozusage" ummla); us=$(cnt "$TMP/nozusage" usmmla)
  if [ "$rc" -eq 1 ] && [ "$s" -eq 0 ] && [ "$u" -eq 0 ] && [ "$us" -eq 0 ]; then ok "ohne Zusage: Aufruf bricht laut mit rc 1 ab, keine MMLA-Befehle im Erzeugnis"; else no "ohne Zusage: rc=$rc, SMMLA $s, UMMLA $u, USMMLA $us"; fi
else no "arm64 ohne Zusage uebersetzt nicht"; fi

if build x86; then
  ( ulimit -c 0; "$TMP/x86" >"$TMP/x86.out" 2>&1 ); rc=$?
  if [ "$rc" -ne 0 ] && grep -q 'nur auf AArch64' "$TMP/x86.out"; then ok "x86-64: Aufruf bricht laut ab (rc=$rc)"; else no "x86-64: kein lauter Abbruch (rc=$rc)"; fi
else no "x86-64 uebersetzt das Testprogramm nicht"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
