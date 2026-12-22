#!/usr/bin/env bash
# tests/rv_floor_ceil_3883_test.sh -- #3883: fFloor/fCeil auf riscv64 rechneten ueber eine int64-
# Wandlung. RISC-V saettigt dabei nach +2^63-1 (nicht 0x8000... wie x86), die Abfrage danach
# fing nur den negativen Ueberlauf: floor(1e300) = 9.2e18, floor(inf) falsch, ceil(-0.5) = +0.0.
# Gemessen wird der WERT, das Vorzeichen der Null ueber 1/x (-inf), auf allen drei Zielen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"; . "$ROOT/tests/lib/qemu.sh"; . "$ROOT/tests/lib/ir_ziele.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
cat > "$TMP/f.lyx" <<'LYX'
fn f(x: f64): f64 { return fFloor(x); }
fn g(x: f64): f64 { return fCeil(x); }
fn r(x: f64): f64 { return fRound(x); }
fn p(x: f64) { PrintF64(x); }
fn main(): int64 {
  var inf: f64 := 1.0e300 * 1.0e300; var nan: f64 := inf - inf; var z: f64 := 0.0 - 0.0; var one: f64 := 1.0;
  p(f(1.0e300)); p(f(inf)); p(g(inf)); p(f(0.0 - inf)); p(f(nan));
  p(one / g(0.0 - 0.5)); p(one / f(z)); p(one / g(0.3));
  p(g(2.5)); p(f(0.0 - 2.5)); p(f(0.0 - 0.5)); p(r(2.5)); p(r(0.0 - 3.5));
  p(g(4503599627370495.5)); p(f(4503599627370496.0)); p(f(0.0 - 4503599627370495.5));
  return 0;
}
LYX
ziele_lauf "$TMP/f.lyx"
WANT=$'1.000000e300\ninf\ninf\n-inf\nnan\n-inf\ninf\n1.000000\n3.000000\n-3.000000\n-1.000000\n2.000000\n-4.000000\n4503599627370496.000000\n4503599627370496.000000\n-4503599627370496.000000'
for z in x86 arm64 riscv64; do
  eval "o=\$OUT_$z"
  if [ "$o" = "$WANT" ]; then pass "$z: fFloor/fCeil/fRound Randfaelle"; else fail "$z: abweichend:"; diff <(echo "$WANT") <(echo "$o") | head -6; fi
done
[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
