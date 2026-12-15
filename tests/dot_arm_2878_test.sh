#!/usr/bin/env bash
# tests/dot_arm_2878_test.sh — #2878: Punktprodukt-Builtins auf AArch64.
#   800 dot_s8(acc, a, b)   SDOT   s8*s8    (+dotprod)
#   801 dot_u8(acc, a, b)   UDOT   u8*u8    (+dotprod)
#   802 dot_us8(acc, a, b)  USDOT  u8*s8    (+i8mm; a vorzeichenlos, b vorzeichenbehaftet)
# acc = 4 x int32 im Speicher (16 Byte), a und b je 16 Byte.
#
# Gemessen: WERT je Lane gegen eine Python-Summe ueber Zufalls- und Randwerte
# unter qemu-aarch64 -cpu max; BEIDSEITIG am Erzeugnis (#1823): SDOT/UDOT/USDOT
# stehen nur mit Zusage im Erzeugnis; ohne Zusage bricht der Aufruf laut ab
# (rc 1); auf x86-64 bricht der Aufruf ebenso laut ab.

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
edge = [0, 1, 127, 128, 255, 0x80, 0x7f]
cases = []
for name in ("dot_s8", "dot_u8", "dot_us8"):
    for _ in range(6):
        a = [rnd.choice(edge) if rnd.random() < 0.3 else rnd.getrandbits(8) for _ in range(16)]
        b = [rnd.choice(edge) if rnd.random() < 0.3 else rnd.getrandbits(8) for _ in range(16)]
        acc = [rnd.randint(-1000000, 1000000) for _ in range(4)]
        cases.append((name, acc, a, b))
L = []
L.append("import std.alloc;")
L.append("fn main(): int64 {")
L.append("  var acc: int64 := alloc(16);")
L.append("  var a: int64 := alloc(16);")
L.append("  var b: int64 := alloc(16);")
L.append("  var k: int64 := 0;")
L.append("  var r: int64 := 0;")
exp = []
for (name, acc, a, b) in cases:
    L.append("  poke32(acc, %d); poke32(acc + 4, %d); poke32(acc + 8, %d); poke32(acc + 12, %d);"
             % tuple(x & 0xFFFFFFFF for x in acc))
    for i, x in enumerate(a): L.append("  poke8(a + %d, %d);" % (i, x))
    for i, x in enumerate(b): L.append("  poke8(b + %d, %d);" % (i, x))
    L.append("  %s(acc, a, b);" % name)
    L.append("  k := 0;")
    L.append("  while (k < 16) { r := peek32(acc + k); PrintLn(r); k += 4; }")
    for kk in range(4):
        tot = acc[kk]
        for j in range(4):
            i = 4 * kk + j
            if name == "dot_s8":   tot += s8(a[i]) * s8(b[i])
            elif name == "dot_u8": tot += a[i] * b[i]
            else:                  tot += a[i] * s8(b[i])
        exp.append(((tot + 2**31) % 2**32) - 2**31)   # Akkumulator ist int32 im Speicher
L.append("  return 0;")
L.append("}")
open(os.path.join(T, "dot.lyx"), "w").write("\n".join(L) + "\n")
open(os.path.join(T, "exp.txt"), "w").write("\n".join(str(v) for v in exp) + "\n")
PY
build() { local n=$1; shift; ( cd "$ROOT" && timeout 600 "$LYXC" "$@" --std-path="$ROOT" "$TMP/dot.lyx" -o "$TMP/$n" ) >"$TMP/$n.log" 2>&1; }
cnt() { python3 -I -c "
import struct,sys
b=open(sys.argv[1],'rb').read(); w=[struct.unpack('<I',b[i:i+4])[0] for i in range(0,len(b)-3,4)]
pats={'sdot':0x4E809400,'udot':0x6E809400,'usdot':0x4E809C00}
print(sum((x&0xFFE0FC00)==pats[sys.argv[2]] for x in w))" "$1" "$2"; }
if build hw --target=arm64 --target-cpu=+dotprod,+i8mm; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/hw" > "$TMP/hw.out" ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/hw.out" "$TMP/exp.txt"; then ok "SDOT/UDOT/USDOT unter qemu: alle Lanes gegen Python-Summe, 18 Faelle"; else no "Lanes weichen ab (rc=$rc)"; diff "$TMP/hw.out" "$TMP/exp.txt" | head -4; fi
  s=$(cnt "$TMP/hw" sdot); u=$(cnt "$TMP/hw" udot); us=$(cnt "$TMP/hw" usdot)
  if [ "$s" -ge 1 ] && [ "$u" -ge 1 ] && [ "$us" -ge 1 ]; then ok "Erzeugnis mit Zusage: SDOT $s, UDOT $u, USDOT $us"; else no "Erzeugnis mit Zusage ohne alle drei Befehle (SDOT $s, UDOT $u, USDOT $us)"; fi
else no "arm64 mit Zusage uebersetzt nicht"; sed -n 1,3p "$TMP/hw.log"; fi

if build nozusage --target=arm64; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/nozusage" >/dev/null 2>&1 ); rc=$?
  s=$(cnt "$TMP/nozusage" sdot); u=$(cnt "$TMP/nozusage" udot); us=$(cnt "$TMP/nozusage" usdot)
  if [ "$rc" -eq 1 ] && [ "$s" -eq 0 ] && [ "$u" -eq 0 ] && [ "$us" -eq 0 ]; then ok "ohne Zusage: Aufruf bricht laut mit rc 1 ab, kein SDOT/UDOT/USDOT im Erzeugnis"; else no "ohne Zusage: rc=$rc, SDOT $s, UDOT $u, USDOT $us"; fi
else no "arm64 ohne Zusage uebersetzt nicht"; fi

if build x86; then
  ( ulimit -c 0; "$TMP/x86" >"$TMP/x86.out" 2>&1 ); rc=$?
  if [ "$rc" -ne 0 ] && grep -q 'nur auf AArch64' "$TMP/x86.out"; then ok "x86-64: Aufruf bricht laut ab (rc=$rc)"; else no "x86-64: kein lauter Abbruch (rc=$rc)"; fi
else no "x86-64 uebersetzt das Testprogramm nicht"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
