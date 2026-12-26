#!/usr/bin/env bash
# tests/closure_array_lambda_4075_test.sh — #4075: Lambda in einer Funktion mit
# `[N]closure`-Array oder `defer`. Vorher gab der x86-Lambda-Rumpf die Arrays der
# aeusseren Funktion frei (SIGSEGV, f64 wie int64).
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
fn tief() { throw 7; }
fn lauf() {
  var v: [1000]int64;
  var f := fn(x: int64): int64 { return x + 1; };
  v[0] := 1;
  var r: int64 := f(v[0]); PrintLn(r);
  tief();
}
fn main(): int64 {
  try { var t := fn(x: int64): int64 { if x > 0 { throw 5; } return x; }; var r1: int64 := t(1); PrintLn(r1); } catch (e: int64) { PrintLn(e); }
  try { var u := fn(x: int64): int64 { return x + 1; }; var r2: int64 := u(1); PrintLn(r2); tief(); } catch (e: int64) { PrintLn(e); }
  try { var w := fn(x: int64): int64 { defer PrintLn("ld"); tief(); return x; }; var r3: int64 := w(1); PrintLn(r3); } catch (e: int64) { PrintLn(e); }
  try { lauf(); } catch (e: int64) { PrintLn(e); }
  var cl: [1]closure(f64): f64; cl[0] := fn(x: f64): f64 { return x + 0.5; };
  var r: f64 := cl[0](9); PrintLn(r);
  var k: f64 := 0.25; var ce: [1]closure(f64): f64; ce[0] := fn(x: f64): f64 { return x + k; };
  r := ce[0](9); PrintLn(r);
  var ci: [2]closure(int64): int64; var f := fn(x: int64): int64 { return x + 1; }; ci[1] := f;
  var n: int64 := ci[1](9); PrintLn(n);
  {
    defer PrintLn("aussen");
    var g: closure(int64): int64 := fn(x: int64): int64 { defer PrintLn("innen"); return x + 2; };
    n := g(9); PrintLn(n);
  }
  return 0;
}
LYX
WANT="5 2 7 ld 7 2 7 9.500000 9.250000 10 innen 11 aussen"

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

[ $FAIL -eq 0 ] && echo "PASS: closure_array_lambda_4075"
exit $FAIL
