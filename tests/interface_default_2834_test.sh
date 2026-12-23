#!/usr/bin/env bash
# #2834: Default-Methoden in Interfaces und `is Interface`. Gemessen wird der
# WERT des Erzeugnisses; jede Ablehnung an ihrer Meldung.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
export LYXC
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
# gleiche Helfer wie tests/modulname_2833_test.sh
lauf() { # name, erwarteter rc, Ziel, Quelltext
  local q="$TMP/$1.lyx" e="$TMP/$1.bin" run="" rc
  printf '%b' "$4" > "$q"
  case "$3" in
    x86_64) "$LYXC" "$q" -o "$e" --std-path="$ROOT" -I "$TMP" >"$TMP/log" 2>&1 ;;
    *) run="qemu-${3/arm64/aarch64}"; run="${run/riscv/riscv64}"
       command -v "$run" >/dev/null || { echo "SKIP $1 ($3: $run fehlt)"; return; }
       "$LYXC" "$q" --target="$3" -o "$e" --std-path="$ROOT" -I "$TMP" >"$TMP/log" 2>&1 ;;
  esac
  if [ ! -x "$e" ]; then echo "FAIL $1: uebersetzt nicht: $(tail -n3 "$TMP/log")"; FAIL=1; return; fi
  $run "$e" >/dev/null 2>&1; rc=$?
  if [ $rc = "$2" ]; then echo "PASS $1"; else echo "FAIL $1: rc=$rc statt $2"; FAIL=1; fi
}
weist() { # name, Meldung, Quelltext
  printf '%b' "$3" > "$TMP/$1.lyx"
  "$LYXC" "$TMP/$1.lyx" -o "$TMP/$1.bin" --std-path="$ROOT" -I "$TMP" >"$TMP/log" 2>&1
  if [ ! -e "$TMP/$1.bin" ] && grep -q "$2" "$TMP/log"; then echo "PASS $1"
  else echo "FAIL $1: $(grep -i error "$TMP/log" | head -n2)"; FAIL=1; fi
}

cat > "$TMP/d.lyx" <<'E'
type I = interface {
  fn Basis(): int64;
  fn Doppelt(): int64 { return self.Basis() * 2; }
  fn Plus(n: int64): int64 { var s: int64 := 0; var i: int64 := 0; while (i < n) { s := s + self.Doppelt(); i := i + 1; } return s; }
};
type J = interface { fn V(): int64; };
type A = class implements I { v: int64; fn Basis(): int64 { return self.v; } };
type B = class implements I { fn Basis(): int64 { return 1; } fn Doppelt(): int64 { return 100; } };
type C = class extends A { fn V(): int64 { return 0; } };
type D = class extends A implements J { fn V(): int64 { return 0; } };
type E = class { fn Basis(): int64 { return 1; } };
type F = class extends A { fn Doppelt(): int64 { return 77; } };
fn gib(i: I): int64 { return i.Doppelt(); }
fn main(): int64 {
  var a: A := new A(); a.v := 3;
  var b: B := new B();
  var c: C := new C(); c.v := 5;
  var f: F := new F(); f.v := 1;
  var e: E := new E();
  var n: A? := null;
  var i: I := a;
  if (a.Doppelt() != 6) { return 1; }
  if (gib(a) != 6) { return 2; }
  if (gib(b) != 100) { return 3; }
  if (gib(c) != 10) { return 4; }
  if (i.Plus(3) != 18) { return 5; }
  if (b.Plus(2) != 200) { return 6; }
  if (gib(f) != 77) { return 7; }
  var r: int64 := 0;
  if (a is I) { r := r + 1; }
  if (e is I) { r := r + 2; }
  if (a is J) { r := r + 4; }
  if (i is A) { r := r + 8; }
  if (i is I) { r := r + 16; }
  if (i is J) { r := r + 32; }
  if (n is I) { r := r + 64; }
  var d: A := new D();
  if (d is J) { r := r + 128; }
  if (c is I) { r := r + 256; }
  if (r != 1 + 8 + 16 + 128 + 256) { return 8; }
  return 42;
}
E
for z in x86_64 arm64 riscv; do lauf "iface.default.$z" 42 $z "$(sed 's/\\/\\\\/g' "$TMP/d.lyx")"; done
I='type I = interface { fn B(): int64; fn D(): int64 { return self.B() + 1; } };\n'
lauf iface.spaeter-deklariert 5 x86_64 'type A = class implements I { fn B(): int64 { return 4; } };\n'"$I"'fn main(): int64 { var a: A := new A(); return a.D(); }\n'
lauf iface.generisch 8 x86_64 "$I"'type K<T> = class implements I { v: T; fn B(): int64 { return self.v as int64; } };\nfn main(): int64 { var k: K<int64> := new K<int64>(); k.v := 7; var i: I := k; return i.D(); }\n'
printf 'unit u;\npub type I = interface { fn B(): int64; fn D(): int64 { return self.B() + 1; } };\npub type A = class implements I { fn B(): int64 { return 6; } };\n' > "$TMP/u.lyx"
lauf iface.default-in-unit 7 x86_64 'import u;\nfn main(): int64 { var a: A := new A(); return a.D(); }\n'
lauf iface.import-ueberschrieben 3 x86_64 'import u;\ntype Z = class implements I { fn B(): int64 { return 1; } fn D(): int64 { return 3; } };\nfn main(): int64 { var i: I := new Z(); return i.D(); }\n'

# Bindung ohne `virtual`: ueber eine Klasse statisch, ueber das Interface die
# wirkliche Klasse. F ueberschreibt Basis ohne virtual -> die geerbte Kopie von
# Doppelt ruft A.Basis (6); mit virtual/override ruft sie die Ueberschreibung.
cat > "$TMP/s.lyx" <<'E'
type I = interface { fn Basis(): int64; fn Doppelt(): int64 { return self.Basis() * 2; } };
type A = class implements I { fn Basis(): int64 { return 3; } };
type F = class extends A { fn Basis(): int64 { return 9; } };
type V = class implements I { virtual fn Basis(): int64 { return 3; } };
type W = class extends V { override fn Basis(): int64 { return 9; } };
type X = class extends W { override fn Basis(): int64 { return 11; } };
type B = class { fn Basis(): int64 { return 1; } fn S(): int64 { return self.Basis(); } };
type G = class extends B { fn Basis(): int64 { return 2; } };
fn gib(i: I): int64 { return i.Doppelt(); }
fn main(): int64 {
  var f: F := new F(); var w: V := new W(); var x: V := new X(); var a: A := f; var i: I := f;
  var g: B := new G();
  if (gib(f) != 6) { return 1; }
  if (gib(w) != 18) { return 2; }
  if (gib(x) != 22) { return 3; }
  if (a.Basis() != 3) { return 4; }
  if (i.Basis() != 9) { return 5; }
  if (f.Basis() != 9) { return 6; }
  if (w.Basis() != 9) { return 7; }
  if (g.Basis() != 1) { return 8; }
  if (g.S() != 1) { return 9; }
  return 42;
}
E
for z in x86_64 arm64 riscv; do lauf "iface.bindung.$z" 42 $z "$(cat "$TMP/s.lyx")"; done

# Default-Methoden ueber Unit-Grenzen: Wurzel-Unit und Nicht-Wurzel-Unit, auf
# allen Zielen; der Rumpf bindet Konstante, pub-Funktion, Zeichenkette und f64.
cat > "$TMP/g.lyx" <<'E'
unit g;
pub con FAKTOR: int64 := 2;
pub fn plus(a: int64): int64 { return a + 1; }
pub type I = interface { fn B(): int64; fn D(): int64 { var t: pchar := "ab"c; var x: f64 := 1.5; var s: int64 := 0; var i: int64 := 0; while (i < FAKTOR) { s := s + self.B(); i := i + 1; } return plus(s) + StrLen(t) + (x * 2.0) as int64; } };
pub type A = class implements I { fn B(): int64 { return 6; } };
E
printf 'unit h;\nimport g;\npub type Y = class implements I { fn B(): int64 { return 2; } };\n' > "$TMP/h.lyx"
W='import g;\nimport h;\ntype Z = class implements I { fn B(): int64 { return 1; } };\ntype Z2 = class extends Z { fn x(): int64 { return 1; } };\ntype K<T> = class implements I { v: T; fn B(): int64 { return self.v as int64; } };\nfn main(): int64 { var i: I := new Z(); var j: I := new Y(); var z: Z2 := new Z2(); var k: K<int64> := new K<int64>(); k.v := 3; if (i.D() != 8) { return 1; } if (j.D() != 10) { return 2; } if (z.D() != 8) { return 3; } if (k.D() != 12) { return 4; } return 42; }\n'
for z in x86_64 arm64 riscv; do lauf "iface.import-default.$z" 42 $z "$W"; done
lauf iface.import-nur-ueber-unit 10 x86_64 'import h;\nfn main(): int64 { var y: Y := new Y(); return y.D(); }\n'
# Namen, die in der Zielunit anders binden wuerden, sind laut
printf 'unit p;\nfn geheim(): int64 { return 5; }\npub type P = interface { fn D(): int64 { return geheim(); } };\n' > "$TMP/p.lyx"
weist iface.import-privat "private Deklaration" 'import p;\ntype Z = class implements P { fn x(): int64 { return 0; } };\nfn main(): int64 { return 0; }\n'
printf 'unit q;\npub fn helfer(): int64 { return 5; }\npub type J = interface { fn D(): int64 { return helfer(); } };\n' > "$TMP/q.lyx"
weist iface.import-verdeckt "wuerde dort gebunden" 'import q;\nfn helfer(): int64 { return 99; }\ntype Z = class implements J { fn x(): int64 { return 0; } };\nfn main(): int64 { return 0; }\n'
weist iface.import-zwei-defaults "zwei Interfaces" 'import g;\nimport q;\ntype Z = class implements I, J { fn B(): int64 { return 0; } };\nfn main(): int64 { return 0; }\n'
weist iface.import-lokal-gegen-import "zwei Interfaces" 'import q;\ntype L = interface { fn D(): int64 { return 1; } };\ntype Z = class implements L, J { fn x(): int64 { return 0; } };\nfn main(): int64 { return 0; }\n'
weist iface.import-abstrakt-fehlt "class missing interface method 'B'" 'import g;\ntype Z = class implements I { fn x(): int64 { return 0; } };\nfn main(): int64 { var i: I := new Z(); return i.B(); }\n'
# #3858: Basis und Interface aus derselben importierten Unit -- Default geerbt
# (Basis implementiert selbst, oder erst die Ableitung), und ueber `pub import`.
printf 'unit g2;\npub type I2 = interface { fn D(): int64 { return 5; } };\npub type A2 = class { x: int64; };\npub type A3 = class {};\npub type J2 = interface { fn D(): int64 { return 6; } fn E(): int64; };\n' > "$TMP/g2.lyx"
printf 'unit h2;\npub import g2;\n' > "$TMP/h2.lyx"
for z in x86_64 arm64 riscv; do
  lauf "iface.import-elternklasse.$z" 18 $z 'import g;\ntype Z = class extends A implements I { fn x(): int64 { return 1; } };\nfn main(): int64 { var i: I := new Z(); return i.D(); }\n'
  lauf "iface.import-basis-ohne-iface.$z" 5 $z 'import g2;\ntype Z = class extends A2 implements I2 { y: int64; };\nfn main(): int64 { var i: I2 := new Z(); return i.D(); }\n'
  lauf "iface.pub-import.$z" 5 $z 'import h2;\ntype Z = class implements I2 { x: int64; };\nfn main(): int64 { var i: I2 := new Z(); return i.D(); }\n'
done
# Unit-Bindung des Rumpfs (FAKTOR, plus) auch ueber `pub import`; derselbe Weg
# zweimal (direkt und weitergereicht) ist kein Doppel-Default.
printf 'unit h3;\npub import g;\n' > "$TMP/h3.lyx"
for z in x86_64 arm64 riscv; do
  lauf "iface.pub-import-bindung.$z" 8 $z 'import h3;\ntype Z = class implements I { fn B(): int64 { return 1; } };\nfn main(): int64 { var i: I := new Z(); return i.D(); }\n'
  lauf "iface.pub-import-raute.$z" 8 $z 'import g;\nimport h3;\ntype Z = class implements I { fn B(): int64 { return 1; } };\nfn main(): int64 { var i: I := new Z(); return i.D(); }\n'
done
# Basis ganz ohne Methode: die Kette ist bekannt, eine fehlende abstrakte Methode ist laut
weist iface.eltern-methodenlos-fehlt "class missing interface method 'E'" 'import g2;\ntype Z = class extends A3 implements J2 { y: int64; };\nfn main(): int64 { var i: J2 := new Z(); return i.E(); }\n'
# eine .lyu traegt keine Ruempfe: laut statt leerer VMT-Platz
printf 'unit n;\npub type N = interface { fn D(): int64 { return 1; } };\n' > "$TMP/n.lyx"
"$LYXC" "$TMP/n.lyx" --compile-unit -I "$TMP" -o "$TMP/n.lyu" --std-path="$ROOT" >/dev/null 2>&1; rm "$TMP/n.lyx"
weist iface.import-lyu "class missing interface method 'D'" 'import n;\ntype Z = class implements N { fn x(): int64 { return 1; } };\nfn main(): int64 { var z: Z := new Z(); return z.D(); }\n'
weist iface.zwei-defaults "zwei Interfaces" "$I"'type J = interface { fn D(): int64 { return 2; } };\ntype A = class implements I, J { fn B(): int64 { return 4; } };\nfn main(): int64 { return 0; }\n'
weist iface.abstrakt-fehlt "class missing interface method 'B'" "$I"'type A = class implements I { fn x(): int64 { return 0; } };\nfn main(): int64 { return 0; }\n'
weist iface.feld "Felder in Interfaces gibt es nicht" 'type I = interface { x: int64; };\nfn main(): int64 { return 0; }\n'
weist iface.is-ohne-klasse "braucht eine Klasse oder ein Interface" "$I"'fn main(): int64 { var x: int64 := 1; if (x is I) { return 1; } return 0; }\n'
# FA-8: die eingesetzte Kopie traegt keine Schranke -- laut, nicht geraten
weist iface.wcet-ohne-schranke "hat selbst kein @wcet" "$I"'type A = class implements I { @wcet(100) fn B(): int64 { return 4; } };\n@wcet(1000)\nfn f(i: I): int64 { return i.D(); }\nfn main(): int64 { var a: A := new A(); return f(a); }\n'
# FA-8: ein Aufruf zaehlt die groesste Schranke aller Fassungen, gleich welche
# Reihenfolge. Ohne das galt die erste im Baum.
X='type X = class implements I { @wcet(1) fn B(): int64 { return 1; } };\n'
Y='type Y = class { fn B(): int64 { var i: int64 := 0; var n: int64 := 100000; while (i < n) { i := i + 1; } return i; } };\n'
S='type I = interface { fn B(): int64; };\n'
weist iface.wcet-fremde-fassung "jede Fassung dieses Namens" "$S$X$Y"'@wcet(10)\nfn f(y: Y): int64 { return y.B(); }\nfn main(): int64 { return f(new Y()); }\n'
Z='type Z = class implements I { @wcet(1000) fn B(): int64 { var i: int64 := 0; while (i < 1000) { i := i + 1; } return i; } };\n'
weist iface.wcet-groesste-schranke "verletzt" "$X$Z"'@wcet(10)\nfn f(i: I): int64 { return i.B(); }\nfn main(): int64 { return f(new Z()); }\n'"$S"
lauf iface.wcet-signatur-und-is 3 x86_64 "$S$X"'type W = class implements I { @wcet(2) fn B(): int64 { return 3; } };\n@wcet(2)\nfn f(i: I): int64 { if (i is W) { return i.B(); } return 0; }\nfn main(): int64 { return f(new W()); }\n'
D='type I = interface { fn B(): int64; @wcet(20) fn D(): int64 { var s: int64 := 0; var i: int64 := 0; while (i < 4) { s := s + self.B(); i := i + 1; } return s; } };\n'
K='type A = class implements I { @wcet(1) fn B(): int64 { return 4; } };\n@wcet(20)\nfn f(i: I): int64 { return i.D(); }\nfn main(): int64 { var a: A := new A(); return f(a); }\n'
lauf iface.wcet-default 16 x86_64 "$D$K"
weist iface.wcet-default-verletzt "verletzt" "${D/wcet(20)/wcet(3)}$K"
weist iface.wcet-signatur "ohne Rumpf" 'type I = interface { @wcet(3) fn B(): int64; };\nfn main(): int64 { return 0; }\n'
weist iface.wcet-rekursion "rekursiv" "$S"'type X = class implements I { @wcet(5) fn B(): int64 { return 1; } };\ntype R = class { @wcet(5) fn B(): int64 { return self.B(); } };\n@wcet(50)\nfn f(r: R): int64 { return r.B(); }\nfn main(): int64 { return 0; }\n'
printf 'unit w;\npub type Q = class { fn B(): int64 { return 1; } };\n' > "$TMP/w.lyx"
weist iface.wcet-import "importierten Unit" 'import w;\n'"$S$X"'@wcet(10)\nfn f(q: Q): int64 { return q.B(); }\nfn main(): int64 { return 0; }\n'
# Abstrakte Methode MIT Elternklasse: die Kette wird gelesen (lokal am Knoten,
# importiert ueber mthTab). Fehlt sie in der ganzen Kette: laut; liefert sie
# ein Vorfahr: laeuft und trifft dessen Fassung. Davor war das eine Fehlstelle
# (importiertes Interface: stuerzte ab) bzw. falsch abgewiesen (lokales).
printf 'unit k;\npub type J = interface { fn M(): int64; };\npub type P = class { fn y(): int64 { return 0; } };\npub type Q = class { fn M(): int64 { return 5; } };\n' > "$TMP/k.lyx"
weist iface.eltern-importiert-fehlt "class missing interface method 'M'" 'import k;\ntype Z = class extends P implements J { fn x(): int64 { return 1; } };\nfn main(): int64 { var i: J := new Z(); return i.M(); }\n'
weist iface.eltern-lokal-ueber-import-fehlt "class missing interface method 'M'" 'import k;\ntype L = class { fn y(): int64 { return 0; } };\ntype Z = class extends L implements J { fn x(): int64 { return 1; } };\nfn main(): int64 { var i: J := new Z(); return i.M(); }\n'
weist iface.eltern-lokal-fehlt "class missing interface method 'M'" 'type J = interface { fn M(): int64; };\ntype L = class { fn y(): int64 { return 0; } };\ntype Z = class extends L implements J { fn x(): int64 { return 1; } };\nfn main(): int64 { return 0; }\n'
for z in x86_64 arm64 riscv; do
  lauf "iface.eltern-importiert-liefert.$z" 5 $z 'import k;\ntype Z = class extends Q implements J { fn x(): int64 { return 1; } };\nfn main(): int64 { var i: J := new Z(); return i.M(); }\n'
  lauf "iface.eltern-lokal-liefert.$z" 4 $z 'type J = interface { fn M(): int64; };\ntype L = class { fn M(): int64 { return 4; } };\ntype Z = class extends L { fn x(): int64 { return 1; } };\ntype W = class extends Z implements J { fn x2(): int64 { return 1; } };\nfn main(): int64 { var i: J := new W(); return i.M(); }\n'
done
exit $FAIL
