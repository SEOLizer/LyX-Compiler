#!/usr/bin/env bash
# tests/closure_typ_3171_test.sh — #3171: `closure(T): R`, der Typ fuer
# einfangende Lambdas (Satz {Code, Umgebung}).
#
# Gemessen wird die Ausgabe auf x86_64, arm64 und riscv64 (qemu) gegen den
# festen Sollwert: Uebergabe (Funktion, Methode, importierte Funktion, Lambda,
# blanke Funktion), zwei Umgebungen nebeneinander, Lebensdauer nach zwei
# weiteren Rahmen, Aufrufzaehler. Gegenseite: was nur eine Adresse traegt
# (`fn(...)`), weist weiter ab (#1249), und die nicht umgesetzten Formen weisen
# beim Uebersetzen ab.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

cat > "$TMP/cllib.lyx" <<'LYX'
unit cllib;
pub fn LibRuf(g: closure(int64): int64, v: int64): int64 { return g(v); }
LYX
cat > "$TMP/p.lyx" <<'LYX'
import cllib;
var gz: int64 := 0;
fn Wende(g: closure(int64): int64, v: int64): int64 { gz := gz + 1; return g(v); }
fn Zwei(g: closure(int64): int64, h: closure(int64): int64): int64 { return g(5) * 1000 + h(5); }
fn dbl(x: int64): int64 { return x*2; }
fn Mach(n: int64): closure(int64): int64 { return fn(x: int64): int64 { return x + n; }; }
fn Weiter(g: closure(int64): int64): int64 { return Wende(g, 1); }
fn Stoer(a: int64): int64 { var b: int64[64]; var i: int64 := 0; while (i < 64) { b[i] := a + i; i := i + 1; } return b[63]; }
type K = class { n: int64; fn Ruf(g: closure(int64): int64): int64 { return g(self.n); } };
fn zahl(v: int64) { PrintInt(v); PrintStr(" "); }
fn main(): int64 {
  var offset := 10;
  var f := fn(x: int64): int64 { return x + offset; };
  zahl(Wende(f, 5));
  zahl(Wende(fn(x: int64): int64 { return x + offset; }, 5));
  zahl(Wende(dbl, 7));
  zahl(Zwei(Mach(10), Mach(100)));
  var a: closure(int64): int64 := Mach(10);
  var b: closure(int64): int64 := Mach(100);
  var c: closure(int64): int64 := dbl;
  var x: int64 := Stoer(1) + Stoer(2);
  zahl(a(5)); zahl(b(5)); zahl(a(5)); zahl(c(4));
  a := dbl; zahl(a(21));
  a := f; zahl(Weiter(a));
  offset := 0; zahl(Wende(f, 5));
  var k := new K(); k.n := 4; zahl(k.Ruf(f));
  zahl(LibRuf(f, 1)); zahl(LibRuf(dbl, 1));
  var kette := fn(g: int64): int64 { return f(g) + 100; };
  zahl(LibRuf(kette, 5));
  zahl(gz);
  return 0;
}
LYX
SOLL="15 15 14 15105 15 105 15 8 42 11 15 14 11 2 115 5 "
: closure.gueltig
for ziel in x86_64 arm64 riscv64; do
  q=""; t=""
  [ $ziel = arm64 ] && { q="${QEMU_ARM64:-qemu-fehlt}"; t=--target=arm64; }
  [ $ziel = riscv64 ] && { q="${QEMU_RISCV64:-qemu-fehlt}"; t=--target=riscv64; }
  if [ -n "$q" ] && ! command -v "$q" >/dev/null; then echo "SKIP: $q fehlt"; continue; fi
  if ! (cd "$TMP" && "$LYXC" p.lyx --std-path="$ROOT" $t -o p_$ziel > p_$ziel.log 2>&1); then
    fail "$ziel: uebersetzt nicht: $(grep -im3 error "$TMP/p_$ziel.log")"; continue; fi
  ist="$(timeout 20 $q "$TMP/p_$ziel")"; rc=$?
  [ $rc = 0 ] && [ "$ist" = "$SOLL" ] || fail "$ziel: rc=$rc Ausgabe '$ist' statt '$SOLL'"
done

# Methoden: virtuell mit super, statisch, ueber ein Interface.
cat > "$TMP/e.lyx" <<'LYX'
type B = class { n: int64; virtual fn M(g: closure(int64): int64): int64 { return g(self.n); }
  static fn S(g: closure(int64): int64): int64 { return g(1); } };
type D = class extends B { override fn M(g: closure(int64): int64): int64 { return super.M(g) + 1000; } };
type I = interface { fn Q(g: closure(int64): int64): int64; };
type C = class implements I { fn Q(g: closure(int64): int64): int64 { return g(4); } };
fn dbl(x: int64): int64 { return x*2; }
fn main(): int64 {
  var o := 10;
  var f := fn(x: int64): int64 { return x + o; };
  var d := new D(); d.n := 2;
  var b: B := d;
  PrintInt(b.M(f)); PrintStr(" ");
  PrintInt(d.M(dbl)); PrintStr(" ");
  PrintInt(B.S(f)); PrintStr(" ");
  PrintInt(B.S(dbl)); PrintStr(" ");
  var q: I := new C();
  PrintInt(q.Q(f)); PrintStr(" ");
  PrintInt(q.Q(dbl)); PrintStr("\n");
  return 0;
}
LYX
for ziel in x86_64 arm64 riscv64; do
  q=""; t=""
  [ $ziel = arm64 ] && { q="${QEMU_ARM64:-qemu-fehlt}"; t=--target=arm64; }
  [ $ziel = riscv64 ] && { q="${QEMU_RISCV64:-qemu-fehlt}"; t=--target=riscv64; }
  if [ -n "$q" ] && ! command -v "$q" >/dev/null; then continue; fi
  if ! (cd "$TMP" && "$LYXC" e.lyx --std-path="$ROOT" $t -o e_$ziel > e_$ziel.log 2>&1); then fail "$ziel: e.lyx uebersetzt nicht"; continue; fi
  ist="$(timeout 20 $q "$TMP/e_$ziel")"
  [ "$ist" = "1012 1004 11 2 14 8" ] || fail "$ziel: Methoden '$ist'"
done

# Struct-/Klassenfeld und `[N]closure`-Element (Rest von #3171). Gezaehlt wird
# ueber eine Modulvariable, die der Rumpf schreibt (der Seiteneffekt belegt
# zugleich: ein einfangendes Lambda darf Modulvariablen schreiben).
cat > "$TMP/flib.lyx" <<'LYX'
unit flib;
pub type Cb = struct { g: closure(int64): int64; };
pub type Box = class { h: closure(int64): int64; };
pub fn Ruf(c: Cb, v: int64): int64 { return c.g(v); }
LYX
cat > "$TMP/f.lyx" <<'LYX'
import flib;
type S = struct { g: closure(int64): int64; };
type K = class { h: closure(int64): int64; f: int64; fn Ruf(v: int64): int64 { return self.h(v); } };
var zaehl: int64 := 0;
fn dbl(x: int64): int64 { return x*2; }
fn Mach(n: int64): closure(int64): int64 { return fn(x: int64): int64 { zaehl := zaehl + 1; return x + n; }; }
fn W(g: closure(int64): int64, v: int64): int64 { return g(v); }
fn Stoer(a: int64): int64 { var b: int64[64]; var i: int64 := 0; while (i < 64) { b[i] := a + i; i := i + 1; } return b[63]; }
fn FuelleS(): S { var s: S; s.g := Mach(10); return s; }
fn zahl(v: int64) { PrintInt(v); PrintStr(" "); }
fn main(): int64 {
  var s: S; var t: S;
  s.g := Mach(10); t.g := Mach(100);
  zahl(s.g(5)); zahl(t.g(5)); zahl(s.g(5));
  var x: int64 := Stoer(1) + Stoer(2);
  zahl(s.g(5));
  var f := s.g; zahl(f(1));
  zahl(W(s.g, 2));
  t.g := s.g; zahl(t.g(3));
  s.g := dbl; zahl(s.g(4)); zahl(W(s.g, 4));
  var off := 7;
  s.g := fn(x: int64): int64 { return x + off; }; zahl(s.g(1));
  var r: S := FuelleS(); zahl(r.g(2));
  var k := new K(); k.h := Mach(1000); zahl(k.h(1)); zahl(k.Ruf(2));
  var a: [3]closure(int64): int64;
  a[0] := Mach(10); a[1] := Mach(100); a[2] := dbl;
  var i: int64 := 0;
  while (i < 3) { zahl(a[i](5)); i := i + 1; }
  zahl(W(a[0], 1)); var e := a[1]; zahl(e(1));
  var u := fn(v: int64): int64 { return a[2](v) + s.g(v); }; zahl(u(1));
  var p: fn(int64): int64 := a[2]; zahl(p(8));
  var c: Cb := Cb { g: fn(v: int64): int64 { return v + off; } };
  zahl(Ruf(c, 1));
  var b := new Box(); b.h := c.g; zahl(b.h(3));
  zahl(zaehl);
  return 0;
}
LYX
FSOLL="15 105 15 15 11 12 13 8 8 8 12 1001 1002 15 105 10 11 101 10 16 8 10 14 "
printf 'fn main(): int64 { var a: [2]closure(int64): int64; PrintInt(a[1](1)); return 0; }\n' > "$TMP/l1.lyx"
printf 'type S = struct { g: closure(int64): int64; };\nfn main(): int64 { var s: S; var f := s.g; PrintInt(f(1)); return 0; }\n' > "$TMP/l2.lyx"
for ziel in x86_64 arm64 riscv64; do
  q=""; t=""
  [ $ziel = arm64 ] && { q="${QEMU_ARM64:-qemu-fehlt}"; t=--target=arm64; }
  [ $ziel = riscv64 ] && { q="${QEMU_RISCV64:-qemu-fehlt}"; t=--target=riscv64; }
  if [ -n "$q" ] && ! command -v "$q" >/dev/null; then continue; fi
  if ! (cd "$TMP" && "$LYXC" f.lyx --std-path="$ROOT" -I . $t -o f_$ziel > f_$ziel.log 2>&1); then
    fail "$ziel: f.lyx uebersetzt nicht: $(grep -im3 error "$TMP/f_$ziel.log")"; continue; fi
  ist="$(timeout 20 $q "$TMP/f_$ziel")"; rc=$?
  [ $rc = 0 ] && [ "$ist" = "$FSOLL" ] || fail "$ziel: Feld/Element rc=$rc '$ist'"
  for l in l1 l2; do   # unbelegt: laut, kein Signal
    (cd "$TMP" && "$LYXC" $l.lyx --std-path="$ROOT" $t -o $l >$l.log 2>&1) || { fail "$ziel: $l uebersetzt nicht"; continue; }
    ist="$(timeout 20 $q "$TMP/$l" 2>&1)"; rc=$?
    [ $rc = 1 ] && case "$ist" in *unbelegtes*) true;; *) false;; esac || fail "$ziel: $l rc=$rc '$ist'"
  done
done

# #3895: `obj.Methode` als closure-Wert auf x86-64 -- Argument (auch geerbt; vorher "Feld nicht
# aufloesbar"), Deklaration, Zuweisung, Rueckgabe. arm64/riscv64 weisen JEDEN dieser Wege beim
# Weiterleiter um (vorher: SIGSEGV im Erzeugnis).
cat > "$TMP/mr.lyx" <<'LYX'
type B = class { v: int64; fn get(x: int64): int64 { return self.v + x; } };
type D = class extends B { w: int64; };
fn ap(g: closure(int64): int64): int64 { return g(2); }
fn main(): int64 {
  var o: B := new B(); o.v := 40;
  var d: D := new D(); d.v := 100;
  PrintInt(ap(o.get)); PrintStr(" "); PrintInt(ap(d.get));
  return 0;
}
LYX
if (cd "$TMP" && "$LYXC" mr.lyx --std-path="$ROOT" -o mr > mr.log 2>&1); then
  ist="$(timeout 20 "$TMP/mr")"; [ "$ist" = "42 102" ] || fail "Methodenreferenz als Argument: '$ist'"
else fail "Methodenreferenz als Argument uebersetzt nicht: $(grep -im2 error "$TMP/mr.log")"; fi
cat > "$TMP/mrv.lyx" <<'LYX'
type B = class { v: int64; fn get(x: int64): int64 { return self.v + x; } fn ap(g: closure(int64): int64): int64 { return g(3); } };
fn m(o: B): closure(int64): int64 { return o.get; }
fn main(): int64 {
  var o: B := new B(); o.v := 40;
  var f: closure(int64): int64 := o.get; PrintInt(f(1)); PrintStr(" ");
  f := o.get; PrintInt(f(2)); PrintStr(" ");
  var r: closure(int64): int64 := m(o); PrintInt(r(3)); PrintStr(" ");
  PrintInt(o.ap(o.get));
  return 0;
}
LYX
(cd "$TMP" && "$LYXC" mrv.lyx --std-path="$ROOT" -o mrv > mrv.log 2>&1) && ist="$(timeout 20 "$TMP/mrv")" && [ "$ist" = "41 42 43 43" ] \
  || fail "Methodenreferenz als Wert: '${ist:-}' $(grep -im2 error "$TMP/mrv.log")"
# arm64/riscv64: derselbe Weg ueber einen Weiterleiter (vorher SIGSEGV, dann abgewiesen).
# mr2: Stelligkeit 7, f64, virtuell auf x86 = Methode des OBJEKTS.
cat > "$TMP/mr2.lyx" <<'LYX'
type B = class { k: int64;
  fn v7(a: int64, b: int64, c: int64, d: int64, e: int64, f: int64, g: int64): int64 { return a*1000000+b*100000+c*10000+d*1000+e*100+f*10+g+self.k; }
  fn leer(): int64 { return self.k; } };
fn a7(g: closure(int64, int64, int64, int64, int64, int64, int64): int64): int64 { return g(1,2,3,4,5,6,7); }
fn a0(g: closure(): int64): int64 { return g(); }
fn main(): int64 { var b: B := new B(); b.k := 1; PrintInt(a7(b.v7)); PrintStr(" "); PrintInt(a0(b.leer)); return 0; }
LYX
(cd "$TMP" && "$LYXC" mr2.lyx --std-path="$ROOT" -o mr2 > mr2.log 2>&1) && [ "$(timeout 20 "$TMP/mr2")" = "1234568 1" ] \
  || fail "x86 Methodenreferenz mit 7/0 Parametern: $(grep -im2 error "$TMP/mr2.log")"
for t in arm64 riscv64; do
  if [ $t = arm64 ]; then q="${QEMU_ARM64:-}"; else q="${QEMU_RISCV64:-}"; fi
  [ -n "$q" ] || { echo "SKIP Methodenreferenz $t: qemu fehlt"; continue; }
  for f in "mr:42 102" "mrv:41 42 43 43" "mr2:1234568 1"; do
    n="${f%%:*}"
    (cd "$TMP" && "$LYXC" $n.lyx --std-path="$ROOT" --target=$t -o ${n}_$t > ${n}_$t.log 2>&1) && ist="$(timeout 20 $q "$TMP/${n}_$t")" && [ "$ist" = "${f#*:}" ] \
      || fail "$t Methodenreferenz $n: '${ist:-}' $(grep -im2 error "$TMP/${n}_$t.log")"
    ist=""
  done
done
printf 'type B = class { virtual fn get(x: int64): int64 { return x + 1; } };\ntype D = class extends B { override fn get(x: int64): int64 { return x + 100; } };\nfn ap(g: closure(int64): int64): int64 { return g(2); }\nfn main(): int64 { var b: B := new D(); PrintInt(ap(b.get)); return 0; }\n' > "$TMP/mrx.lyx"
(cd "$TMP" && "$LYXC" mrx.lyx --std-path="$ROOT" -o mrx > mrx.log 2>&1) && [ "$(timeout 20 "$TMP/mrx")" = 102 ] \
  || fail "virtuelle Methodenreferenz x86: nicht die Methode des Objekts"
for t in arm64 riscv64; do
  if (cd "$TMP" && "$LYXC" mrx.lyx --std-path="$ROOT" --target=$t -o mrx_$t > mrx_$t.log 2>&1); then fail "$t: virtuelle Methodenreferenz angenommen"
  elif ! grep -q "virtuelle Methode" "$TMP/mrx_$t.log"; then fail "$t: andere Meldung: $(head -3 "$TMP/mrx_$t.log")"; fi
done

# #3895: was der Weiterleiter nicht kann, wird abgewiesen (vorher Muell bzw. SIGSEGV im Erzeugnis).
printf 'type I = interface { fn get(x: int64): int64; };\ntype D = class implements I { fn get(x: int64): int64 { return x + 100; } };\nfn ap(g: closure(int64): int64): int64 { return g(2); }\nfn main(): int64 { var i: I := new D(); PrintInt(ap(i.get)); return 0; }\n' > "$TMP/mri.lyx"
printf 'type B = class { fn get(x: int64): int64 { return x + 1; } };\nfn main(): int64 { var b: B := new B(); var f := b.get; PrintInt(f(2)); return 0; }\n' > "$TMP/mru.lyx"
for t in arm64 riscv64; do
  for f in "mri:ein Interface" "mru:ohne Typangabe"; do
    n="${f%%:*}"
    if (cd "$TMP" && "$LYXC" $n.lyx --std-path="$ROOT" --target=$t -o ${n}_$t > ${n}_$t.log 2>&1); then fail "$t: $n angenommen"
    elif ! grep -q "${f#*:}" "$TMP/${n}_$t.log"; then fail "$t $n: andere Meldung: $(head -3 "$TMP/${n}_$t.log")"; fi
  done
done
# virtuell, x86: closure-Variable und -Feld binden das Objekt; der Methodenzeiger bleibt statisch wie bisher.
printf 'type B = class { virtual fn get(x: int64): int64 { return x + 1; } };\ntype D = class extends B { override fn get(x: int64): int64 { return x + 100; } };\ntype H = class { c: closure(int64): int64; };\nfn main(): int64 { var b: B := new D(); var h: H := new H(); var f: closure(int64): int64 := b.get; PrintInt(f(2)); PrintStr(" "); h.c := b.get; PrintInt(h.c(2)); PrintStr(" "); f := b.get; PrintInt(f(2)); PrintStr(" "); var z := b.get; PrintInt(z(2)); return 0; }\n' > "$TMP/mrc.lyx"
(cd "$TMP" && "$LYXC" mrc.lyx --std-path="$ROOT" -o mrc > mrc.log 2>&1) && ist="$(timeout 20 "$TMP/mrc")" && [ "$ist" = "102 102 102 3" ] \
  || fail "virtuelle Methodenreferenz als closure/Zeiger: '${ist:-}' $(grep -im2 error "$TMP/mrc.log")"

# Speicher: 600000 Uebergaben blanker Funktionen duerfen nicht je einen Satz
# belegen (ein Merkplatz je Stelle). Ohne ihn braucht der Lauf ueber 2 GB.
cat > "$TMP/m.lyx" <<'LYX'
var summe: int64 := 0;
fn dbl(x: int64): int64 { return x*2; }
fn tri(x: int64): int64 { return x*3; }
fn Wende(g: closure(int64): int64, v: int64): int64 { return g(v); }
fn Mk(n: int64): fn(int64): int64 { if (n == 0) { return dbl; } return tri; }
fn main(): int64 {
  var i := 0;
  while (i < 200000) {
    summe := summe + Wende(dbl, 1) + Wende(tri, 1);
    var f := Mk(i % 2);
    summe := summe + f(1);
    i := i + 1;
  }
  PrintInt(summe); PrintStr("\n");
  return 0;
}
LYX
(cd "$TMP" && "$LYXC" m.lyx --std-path="$ROOT" -o m >m.log 2>&1) || fail "m.lyx uebersetzt nicht"
ist="$(ulimit -v 100000; timeout 20 "$TMP/m")"; rc=$?
[ $rc = 0 ] && [ "$ist" = 1500000 ] || fail "Speicher: rc=$rc '$ist'"

# Satz -> fn(...): zur Laufzeit laut (rc 1, kein Signal, kein Wert).
cat > "$TMP/r.lyx" <<'LYX'
fn W(g: fn(int64): int64): int64 { return g(1); }
fn C(g: closure(int64): int64): int64 { return W(g); }
fn main(): int64 { var o := 3; PrintInt(C(fn(x: int64): int64 { return x+o; })); return 0; }
LYX
(cd "$TMP" && "$LYXC" r.lyx --std-path="$ROOT" -o r >r.log 2>&1) || fail "r.lyx uebersetzt nicht"
ist="$("$TMP/r" 2>/dev/null)"; rc=$?
[ $rc = 1 ] && case "$ist" in *4*) false;; *) true;; esac || fail "Satz an fn(...): rc=$rc '$ist'"

# Uebersetzung muss abweisen, mit Meldung.
: closure.ungueltig
weise_ab() { # name, erwartete Meldung, Quelltext
  printf '%s\n' "$3" > "$TMP/n.lyx"
  if (cd "$TMP" && "$LYXC" n.lyx --std-path="$ROOT" -o n >n.log 2>&1); then fail "$1: angenommen"
  elif ! grep -q "$2" "$TMP/n.log"; then fail "$1: andere Meldung: $(head -3 "$TMP/n.log")"; fi
}
M='fn main(): int64 { return 0; }'
weise_ab "Literal an fn(...)" "#1249" 'fn W(g: fn(int64): int64, h: closure(int64): int64): int64 { return g(1); }
fn main(): int64 { var o := 3; return W(fn(x: int64): int64 { return x+o; }, fn(x: int64): int64 { return x; }); }'
weise_ab "Array-Feld" "#3171" "type S = struct { g: [2]closure(int64): int64; }; $M"
weise_ab "Array mit Literal" "#3171" 'fn dbl(x: int64): int64 { return x; }
fn main(): int64 { var a: [1]closure(int64): int64 := [dbl]; return 0; }'
weise_ab "Feld fn(...) nimmt kein Einfangen" "#3170" 'type S = struct { g: fn(int64): int64; };
fn main(): int64 { var s: S; var o := 1; s.g := fn(x: int64): int64 { return x+o; }; return 0; }'
weise_ab "dynamisches Array" "#3171" "fn main(): int64 { var a: array<closure(int64): int64>[2]; return 0; }"
weise_ab "Modulvariable" "#3171" "var g: closure(int64): int64; $M"
weise_ab "Typalias" "#3171" "type C = closure(int64): int64; $M"
weise_ab "extern" "#3171" "extern fn q(g: closure(int64): int64): int64 link \"libc.so.6\"; $M"
weise_ab "generisch" "#3171" "fn G<T>(g: closure(int64): int64, v: T): int64 { return 0; } $M"
weise_ab "Lambda-Parameter" "#3171" 'fn main(): int64 { var h := fn(g: closure(int64): int64): int64 { return g(1); }; return 0; }'
weise_ab "als Wert" "#3171" 'fn W(g: closure(int64): int64): int64 { return g(1); }
fn main(): int64 { var p := W; return 0; }'
# `closure` bleibt ein gewoehnlicher Name.
: closure.grenz
printf 'fn main(): int64 { var closure := 3; PrintInt(closure); return 0; }\n' > "$TMP/w.lyx"
(cd "$TMP" && "$LYXC" w.lyx --std-path="$ROOT" -o w >w.log 2>&1) && [ "$("$TMP/w")" = 3 ] || fail "closure als Name"

[ $FAIL = 0 ] && echo "PASS: closure-Typ (#3171)"
exit $FAIL
