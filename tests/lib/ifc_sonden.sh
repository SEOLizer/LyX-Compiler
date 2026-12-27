# Gemeinsame Helfer der IFC-Tests (#3713..#3719). Vorher: ROOT, LYXC gesetzt.
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
PROFIL="${PROFIL:-explicit}"
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
T='@confidential
type Geheim = pchar;
@confidential
type Zahl = int64;'
bau() { printf '%s\n%s\n' "$T" "$1" > "$TMP/p.lyx"
  ( ulimit -v 8000000; timeout 120 "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -I "$TMP" --flow="$PROFIL" -o "$TMP/p" ) > "$TMP/p.log" 2>&1; RC=$?; }
zeig() { grep -m4 -e LYX -e rror "$TMP/p.log"; }
# leck NAME QUELLE [CODE]: Build scheitert mit LYX-FLOW-00x (Vorgabe 001).
leck() { bau "$2"; if [ $RC != 0 ] && grep -q "^LYX-FLOW-${3:-001}" "$TMP/p.log"; then ok "$1"; else nok "$1: rc $RC $(zeig)"; fi; }
# rein NAME QUELLE: uebersetzt ohne Befund und ohne Hinweis.
rein() { bau "$2"; if [ $RC = 0 ] && ! grep -q '^LYX-FLOW' "$TMP/p.log"; then ok "$1"; else nok "$1: rc $RC $(zeig)"; fi; }
# offen NAME QUELLE: uebersetzt, als ungeprueft gemeldet.
offen() { bau "$2"; if [ $RC = 0 ] && grep -q '^LYX-FLOW-004' "$TMP/p.log" && grep -q 'UNPROVEN' "$TMP/p.log"; then ok "$1"; else nok "$1: rc $RC $(zeig)"; fi; }
# im_bericht NAME TEXT: letzte Ausgabe enthaelt TEXT.
im_bericht() { if grep -qF -- "$2" "$TMP/p.log"; then ok "$1"; else nok "$1: fehlt '$2' $(zeig)"; fi; }
m() { printf 'fn main(): int64 { var p: Geheim := "g"c; var z: Zahl := 7; %s return 0; }' "$1"; }
