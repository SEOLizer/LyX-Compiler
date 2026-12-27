#!/usr/bin/env bash
# tests/ifc_modulfluss_4131_test.sh -- Daten, die eine andere Funktion ueber eine
# Modulvariable oder ein Feld in einen Puffer schreibt, erreichen die Senke nie
# still (#4131). Geprueft wird die Meldung AUF der Senkenzeile (//SENKE).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/ifc_sonden.sh"
L='"xxxxxxxxxxxx"c as int64'
senke() { bau "$2"; z="$(grep -n '//SENKE' "$TMP/p.lyx" | cut -d: -f1)"
  if [ $RC = 0 ] && grep -q "^LYX-FLOW-004 [^ ]*p\.lyx:$z:" "$TMP/p.log"; then ok "$1"; else nok "$1: still (rc $RC) $(zeig)"; fi; }

senke modul 'var gBuf: int64 := 0;
fn fuell() { var n: int64 := sys_read(0, gBuf, 8); }
fn main(): int64 {
  var buf: int64 := "xxxxxxxxxxxx"c as int64;
  gBuf := buf;
  fuell();
  PrintLn(buf as pchar); //SENKE
  return 0;
}'

senke feld 'type K = struct { b: int64; };
var gk: K;
fn fuell() { var n: int64 := sys_read(0, gk.b, 8); }
fn main(): int64 {
  var buf: int64 := "xxxxxxxxxxxx"c as int64;
  gk.b := buf;
  fuell();
  PrintLn(buf as pchar); //SENKE
  return 0;
}'

senke alias_modul 'var gBuf: int64 := 0;
var gP: int64 := 0;
fn a() { gP := gBuf; }
fn w() { var n: int64 := sys_read(0, gP, 8); }
fn main(): int64 {
  gBuf := "xxxxxxxxxxxx"c as int64;
  a(); w();
  PrintLn(gBuf as pchar); //SENKE
  return 0;
}'

senke rueckgabe 'var gBuf: int64 := 0;
fn init() { gBuf := "xxxxxxxxxxxx"c as int64; }
fn gib(): int64 { return gBuf; }
fn w() { var n: int64 := sys_read(0, gBuf, 8); }
fn main(): int64 {
  init();
  var p: int64 := gib();
  w();
  PrintLn(p as pchar); //SENKE
  return 0;
}'

senke parameter 'var gBuf: int64 := 0;
fn merk(x: int64) { gBuf := x; }
fn w() { var n: int64 := sys_read(0, gBuf, 8); }
fn main(): int64 {
  var buf: int64 := "xxxxxxxxxxxx"c as int64;
  merk(buf);
  w();
  PrintLn(buf as pchar); //SENKE
  return 0;
}'

senke alias_geheim 'var gBuf: int64 := 0;
var gP: int64 := 0;
fn a() { gP := gBuf; }
fn w(s: Geheim) { memcpy(gP, s as int64, 1); }
fn main(): int64 {
  gBuf := "xxxxxxxxxxxx"c as int64;
  a(); w("g"c);
  PrintLn(gBuf as pchar); //SENKE
  return 0;
}'

senke par_schreiben 'var gBuf: int64 := 0;
fn fuell(s: Geheim) { memcpy(gBuf, s as int64, 8); }
fn main(): int64 {
  var buf: int64 := "xxxxxxxxxxxx"c as int64;
  gBuf := buf; fuell("geheim"c);
  PrintLn(buf as pchar); //SENKE
  return 0;
}'

senke gib_fuellen 'var gBuf: int64 := 0;
fn gib(): int64 { return gBuf; }
fn main(): int64 {
  gBuf := "xxxxxxxxxxxx"c as int64;
  var p: int64 := gib();
  var n: int64 := sys_read(0, p, 8);
  PrintLn(gBuf as pchar); //SENKE
  return 0;
}'

senke klasse 'type K = class { b: int64; fn fuell() { var n: int64 := sys_read(0, self.b, 8); } };
fn main(): int64 {
  var buf: int64 := "xxxxxxxxxxxx"c as int64;
  var c: K := new K(); c.b := buf; c.fuell();
  PrintLn(buf as pchar); //SENKE
  return 0;
}'

senke struct_literal 'type K = struct { b: int64; };
var gk: K;
fn w() { var n: int64 := sys_read(0, gk.b, 8); }
fn main(): int64 {
  var buf: int64 := "xxxxxxxxxxxx"c as int64;
  var k: K := K { b: buf };
  gk := k;
  w();
  PrintLn(buf as pchar); //SENKE
  return 0;
}'

# Der Schreibwert kommt erst vom Aufrufer (Parameter ohne gekennzeichneten Typ).
for w in 'var t: int64 := "yyyy"c as int64; var n: int64 := sys_read(0, t, 4); fuell(t as pchar);:par_fremd' \
         'var g: Geheim := "g"c; fuell(g);:par_geheim_pchar'; do
  senke "${w##*:}" 'var gBuf: int64 := 0;
fn fuell(s: pchar) { poke8(gBuf, StrCharAt(s, 0)); }
fn main(): int64 {
  var buf: int64 := "xxxxxxxxxxxx"c as int64;
  gBuf := buf; '"${w%:*}"'
  PrintLn(buf as pchar); //SENKE
  return 0;
}'
done
# Dieselbe Sache ueber eine .lyu ohne Quelle (nur die Analyse zaehlt, x86 bindet sie nicht).
printf '%s\n' 'unit hilfe;' 'var gBuf: int64 := 0;' 'pub fn merk(x: int64) { gBuf := x; }' \
  'pub fn fuell() { var n: int64 := sys_read(0, gBuf, 8); }' > "$TMP/hilfe.lyx"
( cd "$TMP" && timeout 300 "$LYXC" hilfe.lyx --std-path="$ROOT" --compile-unit --flow=explicit -o hilfe.lyu > cu.log 2>&1 ) || nok "lyu_bau: $(tail -3 "$TMP/cu.log")"
rm "$TMP/hilfe.lyx"
bau 'import hilfe;
fn main(): int64 {
  var buf: int64 := "xxxxxxxxxxxx"c as int64;
  merk(buf); fuell();
  PrintLn(buf as pchar); //SENKE
  return 0;
}'
z="$(grep -n '//SENKE' "$TMP/p.lyx" | cut -d: -f1)"
if grep -q "^LYX-FLOW-004 [^ ]*p\.lyx:$z:" "$TMP/p.log"; then ok lyu_ohne_quelle; else nok "lyu_ohne_quelle: still (rc $RC) $(zeig)"; fi
# Ein std-Ergebnis, in das spaeter ueber einen Alias geschrieben wird.
senke std_direkt 'import std.string;
var gBuf: int64 := 0;
var gP: pchar := "x"c;
type H = struct { p: pchar; };
fn lies() { var n: int64 := sys_read(0, gBuf, 8); }
fn hinein(s: pchar) { var n: int64 := sys_read(0, s as int64, 8); }
fn liesP() { var n: int64 := sys_read(0, gP as int64, 8); }
fn main(): int64 {
  var s: pchar := StrNew(16);
  var t: int64 := s as int64; var n: int64 := sys_read(0, t, 4);
  PrintLn(s); //SENKE
  return 0;
}'
senke std_modul 'import std.string;
var gBuf: int64 := 0;
var gP: pchar := "x"c;
type H = struct { p: pchar; };
fn lies() { var n: int64 := sys_read(0, gBuf, 8); }
fn hinein(s: pchar) { var n: int64 := sys_read(0, s as int64, 8); }
fn liesP() { var n: int64 := sys_read(0, gP as int64, 8); }
fn main(): int64 {
  var s: pchar := StrNew(16);
  gBuf := s as int64; lies();
  PrintLn(s); //SENKE
  return 0;
}'
senke std_modul_pchar 'import std.string;
var gBuf: int64 := 0;
var gP: pchar := "x"c;
type H = struct { p: pchar; };
fn lies() { var n: int64 := sys_read(0, gBuf, 8); }
fn hinein(s: pchar) { var n: int64 := sys_read(0, s as int64, 8); }
fn liesP() { var n: int64 := sys_read(0, gP as int64, 8); }
fn main(): int64 {
  var s: pchar := StrNew(16);
  gP := s; liesP();
  PrintLn(s); //SENKE
  return 0;
}'
senke std_feld 'import std.string;
var gBuf: int64 := 0;
var gP: pchar := "x"c;
type H = struct { p: pchar; };
fn lies() { var n: int64 := sys_read(0, gBuf, 8); }
fn hinein(s: pchar) { var n: int64 := sys_read(0, s as int64, 8); }
fn liesP() { var n: int64 := sys_read(0, gP as int64, 8); }
fn main(): int64 {
  var s: pchar := StrNew(16);
  var h: H; h.p := s; var n: int64 := sys_read(0, h.p as int64, 4);
  PrintLn(s); //SENKE
  return 0;
}'
senke std_parameter 'import std.string;
var gBuf: int64 := 0;
var gP: pchar := "x"c;
type H = struct { p: pchar; };
fn lies() { var n: int64 := sys_read(0, gBuf, 8); }
fn hinein(s: pchar) { var n: int64 := sys_read(0, s as int64, 8); }
fn liesP() { var n: int64 := sys_read(0, gP as int64, 8); }
fn main(): int64 {
  var s: pchar := StrNew(16);
  hinein(s);
  PrintLn(s); //SENKE
  return 0;
}'
# Wie durch(): ein Parameter im Feld macht oeffentliche Aufrufe nicht unbekannt.
rein feld_oeffentlich 'type H = struct { s: pchar; };
fn halt(s: pchar): pchar { var h: H; h.s := s; return h.s; }
fn main(): int64 { var p: Geheim := "g"c; PrintLn(halt("x"c)); return 0; }'
# Ueber einen Funktionszeiger ist nicht zu sehen, wohin der Parameter wandert.
senke par_zeiger 'var gBuf: int64 := 0;
fn fuell(s: pchar) { poke8(gBuf, StrCharAt(s, 0)); }
fn main(): int64 {
  var buf: int64 := "xxxxxxxxxxxx"c as int64;
  var t: int64 := "yyyy"c as int64; var n: int64 := sys_read(0, t, 4);
  var f: fn(pchar) := fuell;
  gBuf := buf; f(t as pchar);
  PrintLn(buf as pchar); //SENKE
  return 0;
}'
# Gegenproben: ohne Schreibzugriff bzw. ohne Weg in ein Modul bleibt es still.
rein modul_ohne_schreiben 'var gMsg: pchar;
fn main(): int64 { gMsg := "rein"c; PrintLn(gMsg); return 0; }'
rein lokal_unberuehrt 'var gBuf: int64 := 0;
fn w() { var n: int64 := sys_read(0, gBuf, 8); }
fn main(): int64 { var lokal: pchar := "rein"c; w(); PrintLn(lokal); return 0; }'
[ $FAIL = 0 ] && echo "ALL PASS"
exit $FAIL
