#!/usr/bin/env bash
# tests/print_alias_4074_test.sh — #4074: `type S = pchar` (auch Kette, Feld,
# Rueckgabe, Modulvariable, Import) und `type B = bool` in PrintLn und `+` auf
# x86_64, arm64, riscv64. Vorher druckte x86 die Adresse, arm64/riscv64 bei
# bool-Alias 1 und brach beim fn-Feld eines importierten Structs ab.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

cat > "$TMP/lib74.lyx" <<'LYX'
pub type S = pchar;
pub type F = f64;
pub type Z = struct { u: fn(f64): f64; };
pub fn gs(): S { return "imp"; }
LYX
cat > "$TMP/m.lyx" <<'LYX'
import lib74;
type T = pchar;
type T2 = T;
type G = f64;
type B = bool;
type C = char;
type P = struct { n: T; g: G; };
type M = method(f64): f64;
type FA = fn(f64): f64;
type K = class { u: FA; m: M; fn q(x: f64): f64 { return x + 2.0; } };
fn h(x: f64): f64 { return x + 1.0; }
fn gt(): T { return "ret"; }
fn pt(p: T) { PrintLn(p); }
var gv: T := "glob";
fn main(): int64 {
  var s: T := "hi"; PrintLn(s);
  var s2: T2 := "hi2"; PrintLn(s2);
  var si: S := "si"; PrintLn(si);
  var p: P; p.n := "feld"; p.g := 1.5; PrintLn(p.n); PrintLn(p.g);
  PrintLn(gt()); PrintLn(gs()); pt("par"); PrintLn(gv);
  var a: [1]T; a[0] := "arr"; PrintLn(a[0]);
  var g: G := 2.5; PrintLn(g);
  var f: F := 3.5; PrintLn(f);
  var b: B := true; PrintLn(b);
  var z: Z; z.u := h; PrintLn(z.u(2.5));
  var k: K := new K(); k.u := h; k.m := k.q; PrintLn(k.u(2.5)); PrintLn(k.m(2.5));
  var fs: [1]FA; fs[0] := h; PrintLn(fs[0](2.5));
  PrintLn(s + "!"); PrintLn(gv + s2);
  return 0;
}
LYX
WANT="hi hi2 si feld 1.500000 ret imp par glob arr 2.500000 3.500000 true 3.500000 3.500000 4.500000 3.500000 hi! globhi2"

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

[ $FAIL -eq 0 ] && echo "PASS: print_alias_4074"
exit $FAIL
