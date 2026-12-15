#!/usr/bin/env bash
# tests/nn_int8_2864_test.sh — #2864 Mindestumfang: std.nn_int8.NnDotS8, das
# int8-Skalarprodukt fuer quantisierte Netze (Hardware SDOT auf arm64 mit
# +dotprod, sonst Software).
#
# Gemessen: der exakte Wert (vorzeichenbehaftete Bytes) fuer Laengen 0, 1, 15, 16,
# 17, 100, 1000, 4097 gegen eine Python-Summe -- unter qemu-aarch64 -cpu max mit
# Zusage, OHNE Zusage (Rueckfall) und auf x86-64 (Rueckfall). Dazu beidseitig am
# Erzeugnis: SDOT nur mit Zusage. VNNI auf x86 (VPDPBUSD) ist NICHT Teil dieses
# Tests; die Gruende stehen in std/nn_int8.lyx und im Bericht zu #2864.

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
rnd = random.Random(2864)
def s8(v): return v - 256 if v >= 128 else v
NS = [0, 1, 15, 16, 17, 100, 1000, 4097]
L = ["import std.alloc;", "import std.nn_int8;", "fn main(): int64 {",
     "  var a: int64 := alloc(4200);", "  var b: int64 := alloc(4200);", "  var s: int64 := 0;"]
exp = []
for n in NS:
    av = [rnd.getrandbits(8) for _ in range(n)]
    bv = [rnd.getrandbits(8) for _ in range(n)]
    # Randwerte beimischen: -128 und 127 (0x80, 0x7f)
    for i in range(0, n, 7):
        av[i] = 0x80 if i % 14 == 0 else 0x7f
        bv[i] = 0x80 if i % 21 == 0 else 0x7f
    for i, x in enumerate(av): L.append("  poke8(a + %d, %d);" % (i, x))
    for i, x in enumerate(bv): L.append("  poke8(b + %d, %d);" % (i, x))
    L.append("  s := NnDotS8(a, b, %d);" % n)
    L.append("  PrintLn(s);")
    exp.append(sum(s8(x) * s8(y) for x, y in zip(av, bv)))
L.append("  return 0;"); L.append("}")
open(os.path.join(T, "nn.lyx"), "w").write("\n".join(L) + "\n")
open(os.path.join(T, "exp.txt"), "w").write("\n".join(str(v) for v in exp) + "\n")
PY
build() { local n=$1; shift; ( cd "$ROOT" && timeout 600 "$LYXC" "$@" --std-path="$ROOT" "$TMP/nn.lyx" -o "$TMP/$n" ) >"$TMP/$n.log" 2>&1; }
cnt() { python3 -I -c "
import struct,sys
b=open(sys.argv[1],'rb').read(); w=[struct.unpack('<I',b[i:i+4])[0] for i in range(0,len(b)-3,4)]
print(sum((x&0xFFE0FC00)==0x4E809400 for x in w))" "$1"; }
if build hw --target=arm64 --target-cpu=+dotprod; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/hw" > "$TMP/hw.out" ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/hw.out" "$TMP/exp.txt"; then ok "arm64 mit +dotprod (SDOT): 8 Laengen bis 4097 gegen Python-Summe"; else no "arm64 SDOT weicht ab (rc=$rc)"; diff "$TMP/hw.out" "$TMP/exp.txt" | head -4; fi
  if [ "$(cnt "$TMP/hw")" -ge 1 ]; then ok "Erzeugnis mit Zusage enthaelt SDOT ($(cnt "$TMP/hw"))"; else no "Erzeugnis mit Zusage ohne SDOT"; fi
else no "arm64 mit Zusage uebersetzt nicht"; sed -n 1,3p "$TMP/hw.log"; fi
if build sw --target=arm64; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/sw" > "$TMP/sw.out" ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/sw.out" "$TMP/exp.txt"; then ok "arm64 ohne Zusage: Rueckfall liefert dieselben Werte"; else no "arm64 Rueckfall weicht ab (rc=$rc)"; fi
  if [ "$(cnt "$TMP/sw")" -eq 0 ]; then ok "Erzeugnis ohne Zusage: kein SDOT"; else no "Erzeugnis ohne Zusage enthaelt SDOT"; fi
else no "arm64 ohne Zusage uebersetzt nicht"; fi
if build x86; then
  ( ulimit -c 0; "$TMP/x86" > "$TMP/x86.out" ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/x86.out" "$TMP/exp.txt"; then ok "x86-64 (Rueckfall) liefert dieselben Werte"; else no "x86-64 weicht ab (rc=$rc)"; fi
else no "x86-64 uebersetzt nicht"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
