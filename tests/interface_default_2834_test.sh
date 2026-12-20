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

weist iface.import-ohne-eigene "nicht ueber Unit-Grenzen" 'import u;\ntype Z = class implements I { fn B(): int64 { return 1; } };\nfn main(): int64 { return 0; }\n'
printf 'unit v;\nimport u;\npub type Y = class implements I { fn B(): int64 { return 1; } };\n' > "$TMP/v.lyx"
weist iface.import-ohne-eigene-in-unit "nicht ueber Unit-Grenzen" 'import v;\nfn main(): int64 { return 0; }\n'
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
exit $FAIL
