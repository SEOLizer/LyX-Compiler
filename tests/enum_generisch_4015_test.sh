#!/usr/bin/env bash
# tests/enum_generisch_4015_test.sh — #4015: generische Nutzlast-Enums (der
# Variantenname folgt aus dem Zieltyp), `var y := Ok(1)` hat den Enum-Typ,
# `==`/`!=` vergleichen Werte (Marke, Felder, pchar nach Inhalt, f64 nach IEEE,
# verschachtelt), auch ueber die Unit-Grenze und generisch. Gemessen wird die Ausgabe auf x86-64, arm64 und riscv64.
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/g.lyx" <<'EOT'
enum Opt<T> { Some(T), None }
enum Res<T, E> { Ok(T), Err(E) }
enum Liste<T> { Cons(T, Liste<T>), Nil }
enum Farbe { Rot(int64), Blau }
type S = struct { o: Opt<int64>; };
var g: Opt<f64> := Some(1.5);
var gn: Opt<int64> := None;
fn halb(x: int64): Res<int64, pchar> { if (x == 0) { return Err("null"c); } return Ok(x / 2); }
fn zeig(r: Res<int64, pchar>) { match r { case Ok(v) => { PrintInt(v); } case Err(e) => { PrintStr(e); } } }
fn zo(o: Opt<int64>) { match o { case Some(v) => { PrintInt(v); } case None => { PrintStr("-"c); } } }
fn summe(l: Liste<int64>): int64 { match l { case Cons(h, t) => { return h + summe(t); } case Nil => {} } return 0; }
fn main(): int64 {
  var a: Opt<int64> := Some(41); var b: Opt<pchar> := Some("x"c); var c: Opt<int64> := Opt.None;
  zo(a); zo(c); match b { case Some(s) => { PrintStr(s); } case None => {} }
  match g { case Some(f) => { PrintFloat(f); } case None => {} }
  zo(gn); gn := Some(7); zo(gn);
  zeig(halb(8)); zeig(halb(0)); zeig(Ok(3)); zeig(Err("e"c));
  var s: S; s.o := Some(9); zo(s.o); s.o := None; zo(s.o);
  var l: Liste<int64> := Cons(1, Cons(2, Cons(3, Nil))); PrintInt(summe(l));
  var f: Opt<Farbe> := Some(Rot(5)); match f { case Some(x) => { match x { case Rot(v) => { PrintInt(v); } case Blau => {} } } case None => {} }
  if (a == None) { PrintStr("J"c); } else { PrintStr("N"c); }
  if (c == None) { PrintStr("J"c); } else { PrintStr("N"c); }
  switch (c) { case None: { PrintStr("n"c); break; } case Some: { PrintStr("s"c); break; } }
  c := Some(12); zo(c);
  var y := Rot(4); match y { case Rot(v) => { PrintInt(v); } case Blau => {} }
  y := Blau; match y { case Rot(v) => {} case Blau => { PrintStr("B"c); } }
  PrintLn(""c);
  return 0;
}
EOT
cat > "$TMP/gu.lyx" <<'EOT'
unit gu;
pub enum Opt<T> { Some(T), None }
pub fn nimm(o: Opt<int64>) { match o { case Some(v) => { PrintInt(v); } case None => { PrintStr("-"c); } } }
pub fn mach(i: int64): Opt<int64> { if (i == 0) { return None; } return Some(i); }
pub fn fm(o: Opt<f64>) { match o { case Some(v) => { PrintFloat(v); } case None => {} } }
EOT
cat > "$TMP/m.lyx" <<'EOT'
import gu;
type C = class {
  w: Opt<int64>;
  fn Create(o: Opt<int64>) { self.w := o; }
  fn Set(o: Opt<int64>) { self.w := o; }
  fn Get(): Opt<int64> { return self.w; }
  fn Leer(): Opt<int64> { return None; }
};
fn main(): int64 {
  var a: Opt<int64> := Some(1); nimm(a); nimm(Some(2)); nimm(None); nimm(mach(3)); nimm(mach(0)); fm(Some(2.5));
  var c: C := new C(Some(4)); nimm(c.w); c.Set(Some(5)); nimm(c.Get()); nimm(c.Leer()); c.w := None; nimm(c.w);
  var arr: Opt<int64>[2] := [Some(6), None]; nimm(arr[0]); nimm(arr[1]); arr[1] := Some(8); nimm(arr[1]);
  var v: array<Opt<int64>>; push(v, Some(9)); nimm(v[0]);
  var y := mach(10); match y { case Some(q) => { PrintInt(q); } case None => {} }
  var z := a; match z { case Some(q) => { PrintInt(q); } case None => {} }
  PrintLn(""c); return 0;
}
EOT
cat > "$TMP/iu.lyx" <<'EOT'
unit iu;
pub enum E { Ok(int64), Nix }
pub type S = struct { e: E; f: E; };
pub type K = class { e: E; fn M(): E { return Ok(1); } };
pub fn mk(i: int64): E { return Ok(i); }
pub var g: E := Ok(1);
EOT

lauf() { # name, datei, erwartete Ausgabe
  for z in linux arm64:${QEMU_ARM64:-qemu-fehlt} riscv64:${QEMU_RISCV64:-qemu-fehlt}; do
    t=${z%%:*}; q=${z#*:}; [ "$q" = linux ] && q=""
    [ "$q" = qemu-fehlt ] && { echo "SKIP $1 $t: qemu fehlt"; continue; }
    rm -f "$TMP/x"
    "$LYXC" "$TMP/$2" --std-path="$ROOT" -I "$TMP" --target="$t" -o "$TMP/x" > "$TMP/c.log" 2>&1
    got=$(ulimit -v 4000000; timeout 30 $q "$TMP/x" 2>&1)
    if [ "$got" = "$3" ]; then ok "$1 $t"; else bad "$1 $t: '$got' $(grep -im1 error "$TMP/c.log")"; fi
  done
}
lauf lokal g.lyx "41-x1.500000-74null3e9-65NJn124B"
lauf unit m.lyx "12-3-2.50000045--6-89101"

meldet() { # name, erwarteter Text, quelltext
  printf '%s\n' "$3" > "$TMP/n.lyx"
  if "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/n.bin" > "$TMP/c.log" 2>&1; then bad "$1: uebersetzt"
  elif grep -qF "$2" "$TMP/c.log"; then ok "$1"
  else bad "$1: $(grep -im1 error "$TMP/c.log")"; fi
}
H='enum Opt<T> { Some(T), None } enum E { Ok(int64), Nix } enum F { Ja(int64), Nein } type S = struct { e: E; f: E; }; fn mk(i: int64): E { return Ok(i); } fn nf(f: F) {} fn np(o: Opt<pchar>) {} fn mo(i: int64): Opt<int64> { return Some(i); }
fn main(): int64 {'
m() { meldet "$1" "$2" "$H $3 return 0; }"; }
V="nur zwei Werte desselben Enums"
Z="ohne eindeutigen Zieltyp"
m vergleich-zahl "$V" 'var y := Ok(1); if (y == 0) {}'
m vergleich-zwei-enums "zweier verschiedener Enums" 'var a: E := Nix; var b: F := Nein; if (a == b) {}'
m vergleich-ordnung "keine Ordnung" 'if (mk(1) < mk(2)) {}'
m fremde-variante "gehoert nicht zum deklarierten Typ" 'var y := Ok(1); y := Ja(1);'
m ohne-ziel "$Z" 'var y := Some(1);'
m ohne-ziel-leer "$Z" 'var y := None;'
m ohne-ziel-int "$Z" 'var a: int64 := None;'
m andere-instanz "anderer benannter Typ" 'var a: Opt<int64> := Some(1); var b: Opt<pchar> := a;'
m argument-instanz "anderer benannter Typ" 'var a: Opt<int64> := Some(1); np(a);'
m argument-fremd "anderer benannter Typ" 'nf(Nix);'
m aufruf-fremd "anderer benannter Typ" 'var a: F := mk(1);'
m aufruf-instanz "anderer benannter Typ" 'var a: Opt<int64> := Some(1); var b: Opt<pchar> := mo(1);'
m nutzlast-typ "Argumenttyp" 'var a: Opt<f64> := Some(1);'
m nutzlast-enum "anderen Enum als das Feld" 'var a: Opt<E> := Some(Ja(1));'
meldet ohne-nutzlast "mindestens eine Variante mit Nutzlast" 'enum X<T> { A, B } fn main(): int64 { return 0; }'
printf 'import iu;\nfn main(): int64 { var s: S; s.e := Ok(1); s.f := Ok(1); var k: K := new K(); k.e := Ok(1);\n  if (s.e == s.f && k.M() == k.M() && k.e == k.M() && g == mk(1) && g != mk(2) && !(k.e != k.e)) { PrintStr("gleich"c); } return 0; }\n' > "$TMP/i.lyx"
lauf werte-import i.lyx "gleich"

# Wertvergleich: erwartete Bits je Gruppe stehen in der Reihenfolge der j()-Aufrufe.
cat > "$TMP/wu.lyx" <<'EOT'
unit wu;
pub enum Farbe { Rot, Blau }
pub enum E { Nix, Zahl(int64), Gleit(f64), Text(pchar), Paar(int64, bool, Farbe) }
pub enum L { Ende, Cons(int64, L) }
pub enum O<T> { Keins, Eins(T) }
pub enum W { Kein, Mit(E, E) }
pub type S = struct { e: E; o: O<pchar>; };
pub var ge: E;
pub fn mk(n: int64): E { return Zahl(n); }
EOT
cat > "$TMP/w.lyx" <<'EOT'
import wu;
fn j(b: bool) { if (b) { PrintStr("1"c); } else { PrintStr("0"c); } }
fn bau(n: int64): L { var l: L := Ende; var i: int64 := 0; while (i < n) { l := Cons(i, l); i := i + 1; } return l; }
fn main(): int64 {
  var a: E := Zahl(5); var b: E := Zahl(5); var c: E := Zahl(6); var n: E := Nix;
  j(a == b); j(a != b); j(a == c); j(a == n); j(n == Nix); j(a == Zahl(5)); j(Zahl(5) != a); j(mk(5) == mk(5)); j(mk(5) == b); PrintStr(" "c);
  var z: f64 := 0.0; var nan: f64 := z / z; var mz: f64 := -1.0 * z;
  var x: E := Gleit(nan); var y: E := Gleit(z); var y2: E := Gleit(mz); var y3: E := Gleit(1.5);
  j(x == x); j(x != x); j(y == y2); j(y3 == y3); j(y == y3); PrintStr(" "c);
  var p: pchar := StrConcat("ab"c, "c"c); var t: E := Text("abc"c); var u: E := Text(p); var v: E := Text("abd"c);
  j(t == u); j(t == v); j(t != u); PrintStr(" "c);
  var q: E := Paar(1, true, Blau); var r: E := Paar(1, true, Blau); var s: E := Paar(1, true, Rot); var s2: E := Paar(1, false, Blau);
  j(q == r); j(q == s); j(q == s2); PrintStr(" "c);
  var l1: L := bau(100000); var l2: L := bau(100000); var l3: L := bau(99999);
  j(l1 == l2); j(l1 == l3); j(l1 != l3); PrintStr(" "c);
  var g1: O<int64> := Eins(3); var g2: O<int64> := Eins(3); var g3: O<pchar> := Eins("x"c); var g4: O<f64> := Eins(nan);
  j(g1 == g2); j(g1 == Eins(3)); j(g1 == Eins(4)); j(g1 == Keins); j(g3 == Eins("x"c)); j(g4 == g4); PrintStr(" "c);
  var w1: W := Mit(Zahl(1), Text("h"c)); var w2: W := Mit(Zahl(1), Text("h"c)); var w3: W := Mit(Zahl(2), Text("h"c)); var w4: W := Mit(Zahl(1), Nix);
  j(w1 == w2); j(w1 == w3); j(w1 == w4); PrintStr(" "c);
  var st: S; st.e := Zahl(5); var arr: [2]E; arr[0] := Zahl(5); arr[1] := Nix; ge := Zahl(5);
  j(st.e == a); j(a == st.e); j(arr[0] == st.e); j(arr[1] == Nix); j(st.e == Nix); j(ge == a); j(ge != Nix); j(ge == mk(5));
  var st2: S; j(st2.e == Nix); PrintLn(""c);
  return 0;
}
EOT
lauf werte w.lyx "100011011 01110 100 100 101 110010 100 111101110"

# Vergleich in der Unit selbst.
cat > "$TMP/vu.lyx" <<'EOT'
unit vu;
pub enum P { Leer, Pt(int64) }
pub fn gleich(a: P, b: P): bool { return a == b; }
EOT
printf 'import vu;\nfn main(): int64 { var a: P := Pt(1); if (gleich(a, Pt(1)) && !gleich(a, Pt(2)) && !gleich(a, Leer)) { PrintStr("ok"c); } return 0; }\n' > "$TMP/v.lyx"
lauf werte-in-unit v.lyx "ok"

# Jede Herkunft eines Werts: Feld, Element und Map-Wert importierter Typen,
# Vererbung, Fn-Zeiger, pop, `var` ohne Typ, nicht-pub Enum als Nutzlastfeld.
# Fehlt eine, werden still Adressen verglichen.
cat > "$TMP/hk.lyx" <<'EOT'
unit hk;
enum Farbe { Rot, Blau }
pub enum E { N, Z(int64), P(Farbe) }
pub type S = struct { a: [2]E; d: array<E>; };
pub type T = struct { inner: S; };
pub type Basis = class { e: E; };
pub type Kind = class extends Basis { k: array<E>; };
pub var ga: array<E>;
pub var gm: Map<int64, E>;
pub fn arr(): array<E> { var r: array<E>; push(r, Z(1)); return r; }
pub fn rot(): E { return P(Rot); }
pub fn zwei(): (E, E) { var x: E := Z(1); var y: E := Z(1); return (x, y); }
EOT
cat > "$TMP/hm.lyx" <<'EOT'
import hk;
fn j(b: bool) { if (b) { PrintStr("1"c); } else { PrintStr("0"c); } }
fn mk(): E { return Z(1); }
fn lz(): (E, E) { var x: E := Z(1); var y: E := Z(1); return (x, y); }
fn main(): int64 {
  var s: S; s.a[0] := Z(1); s.a[1] := Z(1); j(s.a[0] == s.a[1]);
  push(s.d, Z(1)); push(s.d, Z(1)); j(s.d[0] == s.d[1]);
  var t: T; t.inner.a[1] := Z(1); j(t.inner.a[1] == s.a[0]);
  var k: Kind := new Kind(); push(k.k, Z(1)); push(k.k, Z(1)); j(k.k[0] == k.k[1]); k.e := Z(1); j(k.e == k.e);
  push(ga, Z(1)); push(ga, Z(1)); j(ga[0] == ga[1]); gm[1] := Z(1); gm[2] := Z(1); j(gm[1] == gm[2]);
  var m: Map<int64, E>; m[1] := Z(1); m[2] := Z(1); j(m[1] == m[2]);
  var x: array<E>; push(x, Z(1)); push(x, Z(1)); j(pop(x) == pop(x));
  var fp: fn(): E := mk; j(fp() == fp());
  var a: array<E> := arr(); push(a, Z(1)); j(a[0] == a[1]);
  var e := s.a[0]; j(e == s.d[0]);
  j(rot() == rot()); j(rot() != mk());
  var u, v := zwei(); j(u == v); var p, q := lz(); j(p == q);
  PrintLn(""c); return 0;
}
EOT
lauf herkunft hm.lyx "1111111111111111"

# Importierte Methode und Konstruktor: Zieltyp und Identitaet aus der Signatur.
cat > "$TMP/hu.lyx" <<'EOT'
unit hu;
pub enum Zw<T> { Ja(T), Leer }
pub type H = class { w: int64;
  fn Create(o: Zw<int64>) { match o { case Ja(v) => { self.w := v; } case Leer => {} } }
  fn Set(o: Zw<int64>) { match o { case Ja(v) => { PrintInt(v); } case Leer => {} } } };
EOT
printf 'import hu;\nfn main(): int64 { var h: H := new H(Ja(7)); PrintInt(h.w); h.Set(Ja(8)); return 0; }\n' > "$TMP/h.lyx"
lauf methode h.lyx "78"
meldet methode-instanz "anderer benannter Typ" 'import hu; fn main(): int64 { var b: Zw<pchar> := Ja("x"c); var h: H := new H(Leer); h.Set(b); return 0; }'

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
