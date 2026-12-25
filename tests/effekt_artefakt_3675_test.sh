#!/usr/bin/env bash
# tests/effekt_artefakt_3675_test.sh -- #3675: Erzeugnis gegen erreichbare Menge.
# Die Schreibfolge von WriteFile fehlt im Lese-Pilot und steht im Gegentest;
# Fuzzing sucht unerwartete Aufrufziele und Abweichungen in E und Verhalten.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v objdump >/dev/null || { echo "SKIP: objdump fehlt"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
export ROOT LYXC
P="$ROOT/tools/effekt_artefakt.py"
FAIL=0
cd "$TMP" || exit 1
ja() { echo "PASS $1"; }
nein() { echo "FAIL $1"; FAIL=1; }

cat > lesen.lyx <<'LYX'
import std.fs;
import std.alloc;
fn main(): int64 { var buf: pchar := alloc(64) as pchar; var n: int64 := ReadFile("/dev/null"c, buf, 63); return n; }
LYX
sed 's/var n: int64 := ReadFile.*return n; }/return WriteFile("\/dev\/null"c, buf, 1); }/' lesen.lyx > schreiben.lyx

for n in lesen schreiben; do
  timeout 200 "$LYXC" $n.lyx --std-path="$ROOT" --gc-functions-bericht --map-file -o $n > $n.log 2>&1 || nein "$n uebersetzt nicht: $(grep -m3 error $n.log)"
  python3 -I "$P" schreibfolge $n $n.map > $n.folge || nein "$n: schreibfolge"
  if python3 -I "$P" pruefen $n $n.map $n.log > $n.pruef; then ja "$n: $(tail -1 $n.pruef)"; else nein "$n: $(head -5 $n.pruef)"; fi
done
if grep -q 'gc: weggelassen WriteFile' lesen.log && ! grep -q 'WriteFile' lesen.folge && ! grep -q 'O_WRONLY|O_CREAT|O_TRUNC' lesen.folge; then
  ja "Lese-Pilot ohne Schreibfolge"; else nein "Lese-Pilot: $(cat lesen.folge)"; fi
if grep -q 'O_WRONLY|O_CREAT|O_TRUNC in .*WriteFile\|O_WRONLY|O_CREAT|O_TRUNC in main' schreiben.folge; then
  ja "Gegentest enthaelt die Schreibfolge: $(head -1 schreiben.folge)"; else nein "Gegentest ohne Schreibfolge: $(cat schreiben.folge)"; fi

# Gegenprobe des Pruefers: ein "weggelassen", das doch in der Karte steht.
{ cat schreiben.log; echo "  gc: weggelassen WriteFile"; } > falsch.log
if python3 -I "$P" pruefen schreiben schreiben.map falsch.log > f.pruef; then nein "Pruefer meldet falsches weggelassen nicht"; else ja "Pruefer meldet: $(head -1 f.pruef)"; fi

# Feste Startwerte, also reproduzierbar.
if python3 -I "$P" fuzz 25 > fuzz.log 2>&1; then ja "Fuzzing: $(tail -1 fuzz.log)"; else nein "Fuzzing: $(head -20 fuzz.log)"; fi
exit $FAIL
