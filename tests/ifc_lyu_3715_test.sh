#!/usr/bin/env bash
# tests/ifc_lyu_3715_test.sh -- Zusammenfassungen und Kennzeichnungen in der .lyu (#3715).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/ifc_sonden.sh"
unit_bau() { ( cd "$TMP" && timeout 120 "$LYXC" "$1.lyx" --std-path="$ROOT" -I "$TMP" --compile-unit $2 -o "$1.lyu" > cu.log 2>&1 ) || nok "lyu_bau $1: $(tail -3 "$TMP/cu.log")"; }
quellen() {
  printf '%s\n' 'unit netz;' 'import std.net.http;' 'pub fn sende(s: pchar) { HTTPPost("h"c, "/"c, s as int64, 1); }' \
    'pub fn gleich(s: pchar): pchar { return s; }' > "$TMP/netz.lyx"
  printf '%s\n' 'unit mitte;' 'import netz;' 'pub fn weiter(s: pchar) { sende(s); }' > "$TMP/mitte.lyx"
  printf '%s\n' 'unit typen;' '@confidential' 'pub type Kennwort = pchar;' 'pub fn holen(): Kennwort { return "g"c as Kennwort; }' > "$TMP/typen.lyx"
}
ZWEI='import netz;
fn main(): int64 { var p: Geheim := "g"c; sende(p); return 0; }'
DREI='import mitte;
fn main(): int64 { var p: Geheim := "g"c; weiter(p); return 0; }'
TYP='import typen;
fn main(): int64 { PrintLn(holen()); return 0; }'
quellen
leck quelle_zwei "$ZWEI"
leck quelle_drei "$DREI"
leck quelle_typ "$TYP"
unit_bau netz --flow=explicit; unit_bau mitte --flow=explicit; unit_bau typen
rm "$TMP/netz.lyx" "$TMP/mitte.lyx" "$TMP/typen.lyx"
leck lyu_zwei "$ZWEI"
leck lyu_drei "$DREI"
leck lyu_typ "$TYP"
# Nur die Analyse zaehlt: das Binden an eine .lyu ohne Objektcode ist auf x86
# ein eigener, aelterer Mangel.
sauber() { bau "$2"; if grep -q '0 Verstoesse, 0 ungeprueft' "$TMP/p.log"; then ok "$1"; else nok "$1: $(zeig)"; fi; }
sauber lyu_rein 'import netz;
fn main(): int64 { var p: Geheim := "g"c; PrintLn(gleich("x"c)); return 0; }'
leck lyu_rueckgabe 'import netz;
fn main(): int64 { var p: Geheim := "g"c; PrintLn(gleich(p)); return 0; }'
# strict liest den strict-Satz derselben Datei.
PROFIL=strict
leck lyu_strict 'import netz;
fn main(): int64 { var z: Zahl := 7; if (z == 7) { sende("x"c); } return 0; }'
PROFIL=explicit
# Unit ohne Angaben: sichtbar unbekannt, nie oeffentlich.
quellen
unit_bau netz; rm "$TMP/netz.lyx" "$TMP/mitte.lyx"
bau "$ZWEI"
if grep -q '^LYX-FLOW-004' "$TMP/p.log" && grep -q 'UNPROVEN' "$TMP/p.log"; then ok ohne_angaben; else nok "ohne_angaben: $(zeig)"; fi
im_bericht ohne_angaben_genannt 'IFC: Unit ohne IFC-Angaben (nur .lyu) -- unbekannt: netz'
# Ohne `as`: erklaerter Rueckgabetyp, gekennzeichnetes Feld, Modulvariable,
# und eine Grenze in der Unit bleibt als Annahme sichtbar.
printf '%s\n' 'unit fern;' '@confidential' 'pub type Kennwort = pchar;' 'pub type W = struct { a: Kennwort; };' \
  'pub var g: Kennwort := "g"c;' 'pub fn holen(): Kennwort { return "g"c; }' \
  '@cap(system.exit)' 'extern fn puts(s: pchar): int64 link "libc.so.6";' 'pub fn roh(s: pchar) { puts("x"c); }' > "$TMP/fern.lyx"
unit_bau fern --flow=explicit; rm "$TMP/fern.lyx"
leck lyu_ret_typ 'import fern;
fn main(): int64 { PrintLn(holen()); return 0; }'
leck lyu_feld 'import fern;
fn main(): int64 { var w: W; PrintLn(w.a); return 0; }'
leck lyu_pubvar 'import fern;
fn main(): int64 { PrintLn(g); return 0; }'
bau 'import fern;
fn main(): int64 { var p: Geheim := "g"c; roh("x"c); return 0; }'
im_bericht lyu_annahme 'IFC-Vertrauensannahme: Grenze in importierter Funktion roh'
# Falsche Policy-Version: die Angaben gelten nicht. Abgeschnittener Satz: Abbruch.
printf '%s\n' 'unit alt;' 'pub fn nichts(s: pchar) { }' > "$TMP/alt.lyx"; unit_bau alt --flow=explicit; rm "$TMP/alt.lyx"
flick() { python3 -I -c 'import sys
p,wie=sys.argv[1],sys.argv[2]
d=bytearray(open(p,"rb").read())
i=d.find(bytes([26,6,0,0,0,0,0,1,0,0,0]))
assert i>=0
if wie=="version": d[i+7]=2
else: d[i+11+1+4+2+len("nichts")+1]=200   # Zahl der Felder im Satz
open(p,"wb").write(d)' "$TMP/alt.lyu" "$1"; }
cp "$TMP/alt.lyu" "$TMP/alt.gut"
ALT='import alt;
fn main(): int64 { var p: Geheim := "g"c; nichts(p); return 0; }'
flick version; bau "$ALT"
if grep -q 'unbekannt: alt' "$TMP/p.log" && grep -q '^LYX-FLOW-004' "$TMP/p.log"; then ok policy_version; else nok "policy_version: $(zeig)"; fi
cp "$TMP/alt.gut" "$TMP/alt.lyu"; flick kurz; bau "$ALT"
if [ $RC != 0 ] && grep -q 'LYX-IFC-010' "$TMP/p.log"; then ok kaputt; else nok "kaputt: rc $RC $(zeig)"; fi
# Unit ohne Angaben: auch ihre Variablen belegen nichts -- nie PASS, mit und
# ohne Kennzeichnung im Importeur.
printf '%s\n' 'unit stumm;' 'pub var g: pchar := "g"c;' > "$TMP/stumm.lyx"; unit_bau stumm; rm "$TMP/stumm.lyx"
for t in "$T" ''; do
  printf '%s\nimport stumm;\nfn main(): int64 { PrintLn(g); return 0; }\n' "$t" > "$TMP/q.lyx"
  timeout 120 "$LYXC" "$TMP/q.lyx" --std-path="$ROOT" -I "$TMP" --flow=explicit -o "$TMP/q" > "$TMP/p.log" 2>&1
  im_bericht "stumm_unproven_${#t}" 'UNPROVEN'
done
exit $FAIL
