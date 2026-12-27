#!/usr/bin/env bash
# tests/kleinbefunde_4126_test.sh -- #4126.
# 1. Dezimalliteral ab 2^63 an einem int64-Ziel warnt (vorher still negativ);
#    uint64, Hex und -2^63 bleiben still.
# 2. `var a, b := (new K()).t()` (x86 wies ab) und die Zerlegung eines Aufrufs
#    ueber einen Funktionswert (zweiter Wert war still 0 bzw. Muell). Gemessen
#    werden beide WERTE und die Zahl der Konstruktoraufrufe.
# (Lambda-Parameter mit Bereichstyp: tests/bereich_parameter_4107_test.sh.)
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
cd "$TMP" || exit 1

cat > w.lyx <<'LYX'
unit main;
fn f(x: int64): int64 { return x; }
var g: int64 := 9223372036854775808;
fn main(): int64 {
  var a: int64 := 9223372036854775808;
  a := 18446744073709551615;
  PrintInt(9223372036854775808); PrintInt(f(9223372036854775808));
  var u: uint64 := 9223372036854775808;
  var h: int64 := 0xFFFFFFFFFFFFFFFF;
  var m: int64 := -9223372036854775808;
  var k: int64 := 9223372036854775807;
  return 0;
}
LYX
"$LYXC" w.lyx --std-path="$ROOT" -o w >log 2>&1 || fail "w.lyx uebersetzt nicht: $(grep -m2 -i error log)"
ist="$(grep -o '^warning(line [0-9]*): Ganzzahlliteral' log | grep -o '[0-9]*' | tr '\n' ' ')"
[ "$ist" = "3 5 6 7 7 " ] || fail "Warnungen in Zeile '$ist' statt '3 5 6 7 7'"

cat > t.lyx <<'LYX'
unit main;
var n: int64 := 0;
type K = class {
  x: int64;
  fn Create(): void { n := n + 1; }
  fn one(): int64 { return 7; }
  fn t(): (int64, int64) { return (3, 4); }
}
type F = fn(): (int64, int64);
type H = class { c: F; }
fn tf(): (f64, f64) { return (1.5, 2.5); }
type P = class { v: int64; }
fn t(): (int64, int64) { return (5, 6); }
fn tp(): (P, P) { var p: P := new P(); p.v := 8; var q: P := new P(); q.v := 9; return (p, q); }
fn g(p: F): int64 { var a, b := p(); return a*10+b; }
var gf: F;
fn main(): int64 {
  var a, b := (new K()).t();
  PrintInt(a*10+b); PrintStr(" "); PrintInt(n); PrintStr(" ");
  PrintInt(new K().one()); PrintStr(" ");
  var f: F := t;
  var c, d := f(); PrintInt(c*10+d); PrintStr(" ");
  var v := t;
  var e, h := v(); PrintInt(e*10+h); PrintStr(" ");
  PrintInt(g(t)); PrintStr(" ");
  var o: H := new H(); o.c := t;
  var i, j := o.c(); PrintInt(i*10+j); PrintStr(" ");
  gf := t;
  var k, l := gf(); PrintInt(k*10+l); PrintStr(" ");
  var fp: fn(): (P, P) := tp;
  var p, q := fp(); PrintInt(p.v*10+q.v); PrintStr(" ");
  var up := tp;
  var r, s := up(); PrintInt(r.v*10+s.v); PrintStr(" ");
  var w := tf;
  var x, y := w(); PrintFloat(x + y); PrintStr(" ");
  var m := (new K()).t;
  var z0, z1 := m(); PrintInt(z0*10+z1); PrintLn("");
  return 0;
}
LYX
for z in x86_64 arm64 riscv64; do
  q=""; s=""
  [ $z = arm64 ] && { q="${QEMU_ARM64:-qemu-fehlt}"; s=--target=arm64; }
  [ $z = riscv64 ] && { q="${QEMU_RISCV64:-qemu-fehlt}"; s=--target=riscv64; }
  [ -z "$q" ] || command -v "$q" >/dev/null || { echo "SKIP $z: qemu fehlt"; continue; }
  "$LYXC" t.lyx --std-path="$ROOT" $s -o t_$z >log 2>&1 || { fail "$z uebersetzt nicht: $(grep -m2 -i error log)"; continue; }
  ist="$(ulimit -c 0; timeout 20 $q ./t_$z 2>&1)"
  [ "$ist" = "34 1 7 56 56 56 56 56 89 89 4.000000 34" ] || fail "$z: '$ist'"
done

# Ein Funktionswert ohne Tupelrueckgabe hat keinen zweiten Wert.
printf 'unit main;\nfn e(): int64 { return 1; }\nfn main(): int64 { var f: fn(): int64 := e; var a, b := f(); return b; }\n' > n.lyx
for s in "" --target=arm64; do
  "$LYXC" n.lyx --std-path="$ROOT" $s -o n >log 2>&1 && fail "Zerlegung ohne Tupel angenommen $s"
done

[ $FAIL = 0 ] && echo "PASS kleinbefunde_4126"
exit $FAIL
