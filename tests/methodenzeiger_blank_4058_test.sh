#!/usr/bin/env bash
# tests/methodenzeiger_blank_4058_test.sh — #4058: blanke Funktion (und `fn(...)`-Wert,
# Lambda) an jedem `method(...)`-Ziel. Gemessen wird der WERT auf x86_64, arm64 und
# riscv64. Vorher: arm64/riscv64 SIGSEGV an jedem Ziel; x86 an Parameter, Rueckgabe,
# importiertem Parameter und Methodenparameter.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

cat > "$TMP/lib4058.lyx" <<'LYX'
pub type TI = method(int64): int64;
pub fn use(m: TI): int64 { var r: int64 := m(1); return r; }
pub type K = class { pub m: TI; pub fn use(x: TI): int64 { var r: int64 := x(2); return r; } };
LYX
cat > "$TMP/m.lyx" <<'LYX'
import lib4058;
type TM = method(int64): int64;
type B = class { k: int64; fn g(x: int64): int64 { return x + self.k; } };
type H = class { m: TM; fn setze(x: TM) { self.m := x; } };
struct S { m: TM; };
type A = class { m: TM; fn Create(x: TM) { self.m := x; } };
type HC = struct { c: closure(int64): int64; };
fn gib(n: int64): closure(int64): int64 { return fn(x: int64): int64 { return x + n; }; }
var gm: TM;
var gi: TM := plus;
fn plus(x: int64): int64 { return x + 1000; }
fn gibf(): fn(int64): int64 { return plus; }
fn gibm(): TM { return plus; }
fn gibc(): method(int64): int64 { return gibf(); }
fn nimm(m: TM): int64 { var r: int64 := m(1); return r; }
fn p(v: int64) { PrintLn(v); }
fn main(): int64 {
  var r: int64 := 0;
  var t: TM := plus; r := t(1); p(r);
  var u: TM; u := plus; r := u(2); p(r);
  var s: S; s.m := plus; r := s.m(3); p(r);
  var h: H := new H(); h.m := plus; r := h.m(4); p(r);
  h.setze(plus); r := h.m(5); p(r);
  gm := plus; r := gm(6); p(r); r := gi(7); p(r);
  r := nimm(plus); p(r);
  var v: TM := gibm(); r := v(8); p(r);
  var w: TM := gibc(); r := w(9); p(r);
  var x: TM := gibf(); r := x(10); p(r);
  var f: fn(int64): int64 := plus; var y: TM := f; r := y(11); p(r);
  var l: TM := fn(z: int64): int64 { return z + 500; }; r := l(12); p(r);
  var n: int64 := 700;
  var c: TM := fn(z: int64): int64 { return z + n; }; r := c(13); p(r);
  var cc: closure(int64): int64 := t; r := cc(14); p(r);
  r := use(plus); p(r);
  var k: K := new K(); r := k.use(plus); p(r);
  k.m := plus; r := k.m(3); p(r);
  var b: B := new B(); b.k := 40;
  var o: TM := b.g; r := o(2); p(r);
  r := nimm(b.g); p(r);
  var a: A := new A(plus); r := a.m(1); p(r);
  var sl: S := S { m: plus }; r := sl.m(2); p(r);
  var ar: [2]TM := [plus, b.g]; r := ar[0](3); p(r); r := ar[1](3); p(r);
  var dy: TM[]; push(dy, plus); r := dy[0](4); p(r);
  r := nimm(m: plus); p(r);
  var cv: closure(int64): int64 := fn(z: int64): int64 { return z + n; }; var tc: TM := cv; r := tc(15); p(r);
  var hc: HC; hc.c := cv; var th: TM := hc.c; r := th(1); p(r);
  var ac: [1]closure(int64): int64; ac[0] := cv; var ta: TM := ac[0]; r := ta(2); p(r);
  var tg: TM := gib(200); r := tg(4); p(r);
  return 0;
}
LYX
WANT="1001 1002 1003 1004 1005 1006 1007 1001 1008 1009 1010 1011 512 713 1014 1001 1002 1003 42 41 1001 1002 1003 43 1004 1001 715 701 702 204"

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

[ $FAIL -eq 0 ] && echo "PASS: methodenzeiger_blank_4058"
exit $FAIL
