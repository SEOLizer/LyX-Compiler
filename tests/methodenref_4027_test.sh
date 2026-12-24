#!/usr/bin/env bash
# tests/methodenref_4027_test.sh — #4027: Methodenreferenzen (`method`-Typ und
# closure-Wert) auf x86_64, arm64 und riscv64.
#
# Gemessen wird der WERT: jede Referenz muss die Methode treffen, die
# `obj.M(..)` riefe (virtuell, Interface, geerbt, importiert), ueber jede Ablage
# (Local, Zuweisung, Feld, Feldkopie, `var f :=`, Argument, Modulvariable,
# Lambda-Erfassung). Vorher: x86 band den method-Typ statisch (101 statt 301) und
# wies Feldkopie, Interface und Modulvariable ab; arm64/riscv64 stuerzten ab oder
# wiesen ab. Dazu der Speicher: 200000 Bindungen an einer Stelle belegten 800 MB.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

mkdir -p "$TMP/u"
cat > "$TMP/u/a.lyx" <<'LYX'
pub type TM = method(int64): int64;
pub type B = class { virtual fn v(x: int64): int64 { return 100 + x; } fn g(x: int64): int64 { return 700 + x; } };
pub type D = class extends B { override fn v(x: int64): int64 { return 300 + x; } };
pub type I = interface { fn w(x: int64): int64; };
pub type C = class implements I { fn w(x: int64): int64 { return 500 + x; } };
pub var um: TM;
pub fn setze() { var b: B := new B(); um := b.g; }
LYX
cat > "$TMP/n.lyx" <<'LYX'
import u.a;
type H = class { p1: TM; };
type E = class extends B { };
type TM9 = method(int64, int64, int64, int64, int64, int64, int64, int64, int64): int64;
type V = class { k: int64;
  fn n(x: int64): int64 { return 200 + x + self.k; }
  virtual fn z(a: int64, b: int64, c: int64, d: int64, e: int64, f: int64, g: int64, h: int64, i: int64): int64 { return a + i * 10 + self.k; }
  fn selbst(): int64 { var m: TM := self.n; return m(1); } };
type W = class extends V { };
var gm: TM;
fn ruf(m: TM): int64 { return m(1); }
fn rc(m: closure(int64): int64): int64 { return m(1); }
fn kopie(x: TM): TM { var q := x; return q; }
fn p(x: int64) { PrintInt(x); PrintStr(" "); }
fn main(): int64 {
  var b: B := new D();
  var a: TM := b.v;  p(a(1));
  var o: I := new C();
  var w: TM := o.w;  p(w(1));
  var c: TM; c := b.v; p(c(2));
  var h: H := new H(); h.p1 := b.v; var h2: H := new H(); h2.p1 := h.p1; p(h2.p1(3));
  var u := b.v; p(u(4));
  p(ruf(o.w));
  gm := b.v; p(gm(5));
  var x: V := new W(); x.k := 7;
  var n9: TM9 := x.z; p(n9(1,0,0,0,0,0,0,0,2));
  p(x.selbst());
  p(rc(b.v)); p(rc(o.w)); p(rc(x.n));
  var f := fn(): int64 { return a(1); };
  var g := fn(): int64 { return u(2); };
  p(f()); p(g());
  var u2 := u; p(u2(3));
  var y: TM := u; p(y(4));
  // nicht die erste Methode einer importierten Klasse, ueber Unterklasse und Unit
  var e: E := new E(); var eg: TM := e.g; p(eg(1)); h.p1 := b.g; p(h.p1(2));
  var m: TM := e.v; var z := m; p(z(3));
  gm := e.g; var z2 := gm; p(z2(4));
  setze(); p(um(5));
  // die Kopie eines method-Werts bleibt ein method-Wert, auch als closure
  p(ruf(z)); gm := z; p(gm(5)); h.p1 := z; p(h.p1(6)); p(rc(z)); p(rc(m)); p(rc(u));
  var k: TM := kopie(z); p(k(7));
  return 0;
}
LYX
SOLL="301 501 302 303 304 501 305 28 208 301 501 208 301 302 303 304 701 702 103 704 705 101 105 106 101 101 301 107 "
# Jede Bindung an derselben Stelle: kein Wachstum bei demselben Objekt, 16 Byte
# statt einer Seite je Wechsel des Empfaengers.
cat > "$TMP/l.lyx" <<'LYX'
type TM = method(int64): int64;
type B = class { fn v(x: int64): int64 { return x; } };
fn ruf(m: TM): int64 { return m(1); }
fn rc(m: closure(int64): int64): int64 { return m(1); }
fn main(): int64 {
  var b: B := new B();
  var d: B := new B();
  var s: int64 := 0; var i: int64 := 0;
  while (i < 100000) { s := s + ruf(b.v) + rc(b.v); i := i + 1; }
  // wechselnder Empfaenger: die alte Referenz behaelt ihr Ziel
  var alt: TM; var j: int64 := 0;
  while (j < 2) { var o: B := b; if (j == 1) { o := d; } var t: TM := o.v; if (j == 0) { alt := t; } s := s + t(1); j := j + 1; }
  i := 0;
  while (i < 100000) { var o: B := b; if ((i % 2) == 1) { o := d; } var t: TM := o.v; s := s + t(1); i := i + 1; }
  PrintInt(s + alt(5));
  return 0;
}
LYX

for ziel in x86_64 arm64 riscv64; do
  q=""; z=""
  [ $ziel = arm64 ] && { q="${QEMU_ARM64:-qemu-fehlt}"; z=--target=arm64; }
  [ $ziel = riscv64 ] && { q="${QEMU_RISCV64:-qemu-fehlt}"; z=--target=riscv64; }
  [ -z "$q" ] || command -v "$q" >/dev/null || { echo "SKIP $ziel: qemu fehlt"; continue; }
  for n in n l; do
    (cd "$TMP" && "$LYXC" $n.lyx --std-path="$ROOT" $z -o ${n}_$ziel > ${n}_$ziel.log 2>&1) \
      || { fail "$ziel $n uebersetzt nicht: $(grep -m2 -i error "$TMP/${n}_$ziel.log")"; continue; }
    ist="$(cd "$TMP" && /usr/bin/time -o kb -f %M timeout 60 $q ./${n}_$ziel 2>&1)"; rc=$?
    soll="$SOLL"; [ $n = l ] && soll=300007
    [ $rc = 0 ] && [ "$ist" = "$soll" ] || fail "$ziel $n rc=$rc '$ist'"
    kb="$(tail -1 "$TMP/kb")"
    [ "$kb" -lt 100000 ] || fail "$ziel $n: $kb kB (Leck je Bindung)"
  done
done

# Ein fn(...)-Parameter traegt keinen Empfaenger: der IR-Weg weist ab (x86 bricht
# bei `var u := o.M` zur Laufzeit ab, #2133).
printf 'type B = class { fn g(x: int64): int64 { return x; } };\nfn rf(m: fn(int64): int64): int64 { return m(1); }\nfn main(): int64 { var b: B := new B(); var u := b.g; return rf(u); }\n' > "$TMP/f.lyx"
for t in arm64 riscv64; do
  if (cd "$TMP" && "$LYXC" f.lyx --std-path="$ROOT" --target=$t -o f_$t > f_$t.log 2>&1); then fail "$t: Methodenzeiger an fn(...) angenommen"
  elif ! grep -q "Methodenzeiger als Argument" "$TMP/f_$t.log"; then fail "$t: andere Meldung: $(head -3 "$TMP/f_$t.log")"; fi
done

[ $FAIL = 0 ] && echo "PASS: Methodenreferenzen (#4027)"
exit $FAIL
