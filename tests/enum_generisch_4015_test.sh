#!/usr/bin/env bash
# tests/enum_generisch_4015_test.sh — #4015: generische Nutzlast-Enums (der
# Variantenname folgt aus dem Zieltyp), `var y := Ok(1)` hat den Enum-Typ,
# Vergleiche zweier Werte (Feld, Aufruf) werden abgewiesen statt Adressen zu
# vergleichen. Gemessen wird die Ausgabe auf x86-64, arm64 und riscv64.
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
V="gegen eine Variante ohne Nutzlast"
Z="ohne eindeutigen Zieltyp"
m feld-vergleich "$V" 'var s: S; s.e := Ok(1); s.f := Ok(1); if (s.e == s.f) {}'
m aufruf-vergleich "$V" 'if (mk(1) == mk(1)) {}'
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
for z in 'var s: S; if (s.e == s.f) {}' 'var k: K := new K(); if (k.M() == k.M()) {}' 'var k: K := new K(); if (k.e == k.e) {}' 'if (g == g) {}'; do
  meldet "import $z" "$V" "import iu; fn main(): int64 { $z return 0; }"
done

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
