#!/usr/bin/env bash
# tests/struct_elem_array_3272_test.sh — Arrays mit Struct-Elementen (#3272, #3270, #3355).
#
# #3272: `var a: Punkt[] := new Punkt[2]; a[1] := p; var q: Punkt := a[1];`
# lieferte auf x86 und arm64 0/0. Ursachen: `new S[n]` belegte n*8 statt
# n*Groesse Byte (Elemente > 8 Byte liegen INLINE, der Lesepfad rechnet mit
# der Groesse), und `a[i] := s` legte die ADRESSE von s in einen 8-Byte-Slot
# statt den Inhalt an die Elementadresse zu kopieren. Die feste Form
# `var a: Punkt[2]; a[1].x := 3` faultete auf arm64/riscv, weil der IR-Weg die
# Zeiger-Slots nicht mit frischen Objekten belegte (docs/ebnf.md, x86 #1109).
# #3270: `items: int64[]` als KLASSENFELD wurde auf x86 nicht als Array
# erkannt (nur `Array<T>`), `self.items[i] := x` meldete #2131.
# #3355: ein globales `[N]S` wurde gemeldet (#1256); jetzt liegen die N
# Objekte im Datenbereich, die Slots zeigen darauf.
#
# Geprueft wird die WIRKUNG: derselbe Wert auf x86, arm64 und riscv64, nicht
# das Uebersetzen. Beide Seiten: die Kopie darf die Quelle NICHT teilen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

ZIELE="x86"
[ -n "$QEMU_ARM64" ] && ZIELE="$ZIELE arm64" || echo "HINWEIS: Emulator fuer arm64 fehlt"
[ -n "$QEMU_RISCV64" ] && ZIELE="$ZIELE riscv" || echo "HINWEIS: Emulator fuer riscv fehlt"

fall() { # name erwartet  (Quelle auf stdin)
  local name="$1" erw="$2" z
  cat > "$TMP/$name.lyx"
  for z in $ZIELE; do
    local opt="" q=""
    [ "$z" = arm64 ] && { opt="--target=arm64"; q="$QEMU_ARM64"; }
    [ "$z" = riscv ] && { opt="--target=riscv"; q="$QEMU_RISCV64"; }
    if ! (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" $opt "$TMP/$name.lyx" -o "$TMP/$name.$z" >"$TMP/$name.$z.log" 2>&1); then
      no "$name $z" "uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/$name.$z.log")"; continue
    fi
    local got
    got=$( cd "$TMP" && timeout 60 $q "$TMP/$name.$z" 2>&1 | tr '\n' ' ' ); got="${got% }"
    if [ "$got" = "$erw" ]; then ok "$name $z: $got"; else no "$name $z" "'$got' erwartet '$erw'"; fi
  done
}
fall repro_3272_new '3 4' <<'LYX'
type Punkt = struct { x: int64; y: int64; };
fn main(): int64 {
  var a: Punkt[] := new Punkt[2];
  var p: Punkt;
  p.x := 3; p.y := 4;
  a[1] := p;
  var q: Punkt := a[1];
  PrintLn(StrFromInt(q.x));
  PrintLn(StrFromInt(q.y));
  return 0;
}
LYX
fall inline_kopie_und_stride '3 4 7 0 3 11' <<'LYX'
type Punkt = struct { x: int64; y: int64; };
fn main(): int64 {
  var a: Punkt[] := new Punkt[3];
  var p: Punkt;
  p.x := 3; p.y := 4;
  a[1] := p;
  p.x := 7;
  a[2] := p;
  var q: Punkt := a[1];
  PrintLn(StrFromInt(q.x));
  PrintLn(StrFromInt(q.y));
  PrintLn(StrFromInt(a[2].x));
  PrintLn(StrFromInt(a[0].x));
  a[1].x := 11;
  PrintLn(StrFromInt(q.x));
  PrintLn(StrFromInt(a[1].x));
  return 0;
}
LYX
fall feste_form_frische_objekte '3 4' <<'LYX'
type Punkt = struct { x: int64; y: int64; };
fn main(): int64 {
  var a: Punkt[2];
  a[1].x := 3; a[1].y := 4;
  PrintLn(StrFromInt(a[1].x));
  PrintLn(StrFromInt(a[1].y));
  return 0;
}
LYX
fall feste_form_kopie_nicht_alias '3 4' <<'LYX'
type Punkt = struct { x: int64; y: int64; };
fn main(): int64 {
  var a: Punkt[2];
  var p: Punkt;
  p.x := 3; p.y := 4;
  a[1] := p;
  p.x := 7;
  var q: Punkt := a[1];
  PrintLn(StrFromInt(q.x));
  PrintLn(StrFromInt(a[1].y));
  return 0;
}
LYX
fall feldarray_3270_und_grosse_structs '25' <<'LYX'
type R = class {
  items: int64[];
  pub fn Init() { self.items := new int64[4]; }
  pub fn Schreibe(i: int64, x: int64) { self.items[i] := x; }
  pub fn Get(i: int64): int64 { return self.items[i]; }
};
fn main(): int64 {
  var q: R := new R();
  q.Init();
  q.Schreibe(1, 25);
  PrintLn(StrFromInt(q.Get(1)));
  return 0;
}
LYX
fall grosser_inline_lauf_und_feld_struct '24750 42 42' <<'LYX'
type P3 = struct { a: int64; b: int64; c: int64; };
type Box = class {
  items: P3[];
  pub fn Init() { self.items := new P3[4]; }
  pub fn Put(i: int64, v: P3) { self.items[i] := v; }
  pub fn GetC(i: int64): int64 { return self.items[i].c; }
};
fn fill(a: P3[], n: int64) {
  var i: int64 := 0;
  while i < n { var t: P3; t.a := i; t.b := i * 2; t.c := i * 3; a[i] := t; i += 1; }
}
fn main(): int64 {
  var a: P3[] := new P3[100];
  fill(a, 100);
  var s: int64 := 0;
  var i: int64 := 0;
  while i < 100 { s += a[i].c + a[i].b; i += 1; }
  PrintLn(StrFromInt(s));
  var b: Box := new Box();
  b.Init();
  var t: P3; t.c := 42;
  b.Put(2, t);
  PrintLn(StrFromInt(b.GetC(2)));
  var f: P3[3];
  f[2] := t;
  t.c := 5;
  PrintLn(StrFromInt(f[2].c));
  return 0;
}
LYX
fall global_3355 '15 0 18 3 4 3' <<'LYX'
type Punkt = struct { x: int64; y: int64; };
var q: [3]Punkt;
fn setze(i: int64, a: int64) { q[i].x := a; q[i].y := a * 2; }
fn main(): int64 {
  setze(0, 5); setze(2, 9);
  PrintLn(StrFromInt(q[0].x + q[0].y));
  PrintLn(StrFromInt(q[1].x));
  PrintLn(StrFromInt(q[2].y));
  var p: Punkt;
  p.x := 3; p.y := 4;
  q[1] := p;
  p.x := 70;
  var r: Punkt := q[1];
  PrintLn(StrFromInt(r.x));
  PrintLn(StrFromInt(q[1].y));
  PrintLn(StrFromInt(len(q)));
  return 0;
}
LYX

echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
