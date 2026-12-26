#!/usr/bin/env bash
# tests/fnarray_ruf_4073_test.sh — #4073: `a[i](args)` auf fn-/method-/closure-Array
# und `PrintLn` darauf (auch Atomics) auf x86_64, arm64, riscv64. Vorher auf den
# IR-Zielen: "IR-Weg kennt den Ausdruck nicht (Knotenart 133)" bzw. "Typ nicht bestimmbar".
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

cat > "$TMP/m.lyx" <<'LYX'
import std.alloc;
type TM = method(int64): int64;
type G = class { v: int64; fn g(x: int64): int64 { return x + self.v; } };
type K = class { t: [2]fn(int64): int64; fn r(): int64 { var v: int64 := self.t[1](7); return v; } };
fn h(x: f64): f64 { return x + 1.0; }
fn d(x: int64): int64 { return x * 2; }
fn plus(x: int64): int64 { return x + 1000; }
fn main(): int64 {
  var a: [1]fn(int64): int64; a[0] := d; var r: int64 := a[0](4); PrintLn(r);
  var cl: [1]closure(int64): int64; cl[0] := d; PrintLn(cl[0](9));
  var f: [2]fn(f64): f64; f[1] := h; PrintLn(f[1](4.5));
  var x: f64 := f[1](2) + 0.25; PrintLn(x);
  var k: K := new K(); k.t[1] := d; PrintLn(k.r()); PrintLn(k.t[1](8));
  var o: G := new G(); o.v := 100;
  var m: [2]TM; m[0] := o.g; m[1] := plus; PrintLn(m[0](1)); PrintLn(m[1](1));
  var c: int64 := alloc(8); poke64(c, 4);
  PrintLn(atomic_cas(c, 4, 9)); PrintLn(atomic_load(c)); PrintLn(atomic_fetch_add(c, 1));
  return 0;
}
LYX
WANT="8 18 5.500000 3.250000 14 16 101 1001 4 9 9"

for z in x86_64 arm64 riscv64; do
  run=""
  if [ "$z" = arm64 ];   then run="$QEMU_ARM64"; fi
  if [ "$z" = riscv64 ]; then run="$QEMU_RISCV64"; fi
  if [ "$z" != x86_64 ] && [ -z "$run" ]; then echo "SKIP: $z (kein qemu)"; continue; fi
  opt=""; [ "$z" != x86_64 ] && opt="--target=$z"
  if ! ( cd "$TMP" && timeout 120 "$LYXC" m.lyx --std-path="$ROOT" $opt -o "m.$z" ) > "$TMP/c.log" 2>&1; then
    fail "$z uebersetzt nicht: $(tail -3 "$TMP/c.log")"; continue
  fi
  got="$(ulimit -v 4000000; timeout 20 $run "$TMP/m.$z" 2>&1 | tr '\n' ' ')"
  [ "${got% }" = "$WANT" ] || fail "$z: erwartet '$WANT', bekam '${got% }'"
done

[ $FAIL -eq 0 ] && echo "PASS: fnarray_ruf_4073"
exit $FAIL
