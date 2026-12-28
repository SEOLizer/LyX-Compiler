#!/usr/bin/env bash
# tests/fnwert_einheit_4125_test.sh -- #4125 (Fn-Typen und Methodenwerte), auf
# x86_64, arm64 und riscv64. Gemessen werden die WERTE (Umrechnung Km -> M).
#  1. `obj.M` passt in ein `method(..): M` mit Einheit.
#  2. fn-Typ mit Einheit INNERHALB einer importierten Unit.
#  3. `var f := o.mm` mit f64- bzw. utype-Ergebnis (arm64/riscv64 lieferten das
#     Bitmuster bzw. wiesen ab).
# Gegenseite: falsche Einheit, Ueberschreibung mit anderer Einheit und eine
# exportierte Deklaration bleiben abgewiesen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
cd "$TMP" || exit 1
mkdir lib

E='dim L;
utype Km: L = 1000;
utype M: L = 1;'

cat > lib/uu.lyx <<LYX
unit uu;
pub dim L;
pub utype Km: L = 1000;
pub utype M: L = 1;
type TF = fn(Km): M;
var gf: TF;
fn conv(x: M): M { return x; }
fn convk(x: Km): M { return x as M; }
fn gib(): TF { return convk; }
fn apply(f: fn(Km): M, x: M): M { return f(x); }
pub fn run(): int64 {
  var g: TF := convk;
  gf := gib();
  var h: fn(M): M := conv;
  var k: M := 3000;
  return (apply(g, k) + gf(2.0 as Km) + h(2.0 as Km)) as int64;
}
LYX
printf 'unit main;\nimport uu;\nfn main(): int64 { PrintInt(run()); PrintLn(""); return 0; }\n' > imp.lyx

cat > m.lyx <<LYX
unit main;
$E
type TC = class {
  k: int64;
  fn conv(x: Km): M { return x as M; }
  fn mm(x: M): M { return x; }
  fn half(x: f64): f64 { return x + 0.5; }
}
type TM = method(Km): M;
fn ap(f: TM): M { return f(5.0 as Km); }
fn main(): int64 {
  var o: TC := new TC();
  var f: TM := o.conv;
  var r: M := f(2.0 as Km);
  PrintInt(r as int64); PrintStr(" ");
  PrintInt(ap(o.conv) as int64); PrintStr(" ");
  var g := o.mm;
  var a: Km := 2;
  PrintInt(g(a) as int64); PrintStr(" ");
  var g2 := g;
  PrintInt(g2(a) as int64); PrintStr(" ");
  var h := o.half;
  PrintFloat(h(2.0)); PrintStr(" ");
  var h2 := h;
  PrintFloat(h2(3.0)); PrintLn("");
  return 0;
}
LYX

for z in x86_64 arm64 riscv64; do
  q=""; s=""
  [ $z = arm64 ] && { q="${QEMU_ARM64:-qemu-fehlt}"; s=--target=arm64; }
  [ $z = riscv64 ] && { q="${QEMU_RISCV64:-qemu-fehlt}"; s=--target=riscv64; }
  [ -z "$q" ] || command -v "$q" >/dev/null || { echo "SKIP $z: qemu fehlt"; continue; }
  for p in "m:2000 5000 2000 2000 2.500000 3.500000" "imp:7000"; do
    n="${p%%:*}"
    "$LYXC" $n.lyx --std-path="$ROOT" -I lib $s -o ${n}_$z >log 2>&1 || { fail "$z $n uebersetzt nicht: $(grep -m2 -i error log)"; continue; }
    ist="$(ulimit -c 0; timeout 20 $q ./${n}_$z 2>&1)"
    [ "$ist" = "${p#*:}" ] || fail "$z $n: '$ist'"
  done

  # nein <name> <Meldung>: x.lyx muss abgewiesen werden
  nein() {
    if "$LYXC" x.lyx --std-path="$ROOT" -I lib $s -o x >log 2>&1; then fail "$z $1: angenommen"
    elif ! grep -q "$2" log; then fail "$z $1: $(grep -m2 -i error log)"; fi
  }
  printf 'unit main;\n%s\ntype TC = class { fn c(x: M): M { return x; } }\nfn main(): int64 { var o: TC := new TC(); var f: method(Km): M := o.c; return 0; }\n' "$E" > x.lyx
  nein "falsche Einheit" "dieselben Einheiten"
  printf 'unit main;\n%s\ntype B = class { virtual fn c(x: Km): M { return x as M; } }\ntype D = class extends B { override fn c(x: M): M { return x; } }\nfn main(): int64 { var o: B := new D(); var f: method(Km): M := o.c; return 0; }\n' "$E" > x.lyx
  nein "Ueberschreibung" "anderen Einheiten"
  printf 'unit main;\n%s\ntype A = class { fn m(x: M): M { return x; } }\ntype B = class { fn m(x: int64): int64 { return x; } }\nfn main(): int64 { var a: A := new A(); var f := a.m; var k: Km := 2; PrintInt(f(k) as int64); return 0; }\n' "$E" > x.lyx
  "$LYXC" x.lyx --std-path="$ROOT" $s -o x_$z >log 2>&1 && [ "$(ulimit -c 0; timeout 20 $q ./x_$z)" = 2000 ] || fail "$z fremde gleichnamige Methode: $(grep -m2 -i error log)"
  printf 'unit main;\nimport ex;\nfn main(): int64 { return 0; }\n' > x.lyx
  for d in 'pub fn a(f: fn(Km): M): int64 { return 0; }' \
           'fn d(x: Km): M { return x as M; } pub fn a(): fn(Km): M { return d; }' \
           'pub var v: fn(Km): M;' \
           'pub type S = struct { f: fn(Km): M; };'; do
    printf 'unit ex;\npub dim L;\npub utype Km: L = 1000;\npub utype M: L = 1;\n%s\n' "$d" > lib/ex.lyx
    nein "export '$d'" "exportierten Deklaration"
  done
done

[ $FAIL = 0 ] && echo "PASS fnwert_einheit_4125"
exit $FAIL
