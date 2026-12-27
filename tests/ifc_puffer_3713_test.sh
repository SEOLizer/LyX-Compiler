#!/usr/bin/env bash
# tests/ifc_puffer_3713_test.sh -- ein Geheimnis oder Fremddaten in einem Puffer
# erreichen eine Senke NIE still (#3713). Jede Sonde verlangt eine LYX-FLOW-
# Meldung auf der Senkenzeile (Zeile mit //SENKE), einmal ueber peek8 und einmal
# ueber den Zeiger als Zeichenkette.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/ifc_sonden.sh"
# sonde NAME ALLOC KOPF FUELLEN: FUELLEN bringt Daten in `buf`.
sonde() {
  for lese in 'PrintInt(peek8(buf));' 'PrintLn(buf as pchar);' 'PrintInt(atomic_fetch_add(buf, 0));'; do
    case $lese in *atomic*) n="${1}_atomar" ;; PrintInt*) n="${1}_peek" ;; *) n="${1}_zeiger" ;; esac
    bau "var s: Geheim := \"g\"c;
$3
fn main(): int64 {
  var buf: int64 := $2;
  $4
  $lese //SENKE
  return 0;
}"
    z="$(grep -n '//SENKE' "$TMP/p.lyx" | cut -d: -f1)"
    if grep -q "^LYX-FLOW-00[1-4] [^ ]*p\.lyx:$z:" "$TMP/p.log"; then ok "$n"; else nok "$n: still (rc $RC) $(zeig)"; fi
  done
}
PUT='poke8(x, StrCharAt(s, 0));'
for a in std mmap; do
  case $a in
    std)       A='alloc(64)'; I='import std.alloc;' ;;
    mmap)      A='mmap(0, 64, 3, 34, 0 - 1, 0)'; I='' ;;
  esac
  sonde "$a-direkt"   "$A" "$I" 'var x: int64 := buf; '"$PUT"
  sonde "$a-modul"    "$A" "$I
var g: int64 := 0;
fn fuell() { var x: int64 := g; $PUT }" 'g := buf; fuell();'
  sonde "$a-feld"     "$A" "$I
type K = struct { b: int64; };" 'var k: K; k.b := buf; var x: int64 := k.b; '"$PUT"
  sonde "$a-klasse"   "$A" "$I
type C = class { b: int64; fn fuell() { var x: int64 := self.b; $PUT } };" 'var c: C := new C(); c.b := buf; c.fuell();'
  sonde "$a-rechnung" "$A" "$I" 'var q: int64 := buf + 8; var x: int64 := q - 8; '"$PUT"
  sonde "$a-rueckgabe" "$A" "$I
fn gib(v: int64): int64 { return v; }" 'var x: int64 := gib(buf); '"$PUT"
  sonde "$a-aufgerufen" "$A" "$I
fn fuell(x: int64) { $PUT }" 'fuell(buf);'
  sonde "$a-kiste"    "$A" "import std.alloc;" 'var kiste: int64 := alloc(8); poke64(kiste, buf); var x: int64 := peek64(kiste); '"$PUT"
  sonde "$a-feld_fn"  "$A" "$I
type K = struct { b: int64; };
var gk: K;
fn merk(v: int64) { gk.b := v; }
fn fuell() { var x: int64 := gk.b; $PUT }" 'merk(buf); fuell();'
  # Fremddaten aus eigenen Syscalls.
  sonde "$a-read"     "$A" "$I" 'var n: int64 := sys_read(0, buf, 8);'
  sonde "$a-read_modul" "$A" "$I
var g: int64 := 0;
fn fuell() { var n: int64 := sys_read(0, g, 8); }" 'g := buf; fuell();'
  sonde "$a-read_aufgerufen" "$A" "$I
fn fuell(x: int64) { var n: int64 := sys_read(0, x, 8); }" 'fuell(buf);'
  sonde "$a-recv"     "$A" "$I" 'var n: int64 := sys_recvfrom(0, buf, 8, 0, 0, 0);'
done
# Ein von std zurueckgegebener Puffer, spaeter ueber Modulvariable, Feld oder
# Syscall beschrieben. StrReverse gibt seinen Parameter zurueck.
sonde std_helfer 'StrReverse("xxxxxxx"c) as int64' 'import std.string;
var g: int64 := 0;
fn fuell() { var x: int64 := g; poke8(x, StrCharAt(s, 0)); }' 'g := buf; fuell();'
sonde std_feld_fn 'StrReverse("xxxxxxx"c) as int64' 'import std.string;
type K = struct { b: int64; };
var gk: K;
fn merk(v: int64) { gk.b := v; }
fn fuell() { var x: int64 := gk.b; poke8(x, StrCharAt(s, 0)); }' 'merk(buf); fuell();'
sonde std_read 'StrReverse("xxxxxxx"c) as int64' 'import std.string;
var g: int64 := 0;
fn fuell() { var n: int64 := sys_read(0, g, 8); }' 'g := buf; fuell();'
exit $FAIL
