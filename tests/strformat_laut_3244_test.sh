#!/bin/bash
# #3244 (1): StrFormat mit einem Laufzeitformat und unbekanntem Spezifizierer
# bricht laut ab. Vorher kam `%z` still zurueck (rc 0) und ein Argument wurde
# verbraucht. Gemessen am Erzeugnis: rc und Ausgabe; die gueltigen Spezifizierer
# (%d %s %x %08x %%) muessen weiter exakt den erwarteten Text liefern.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000

cat > "$T/unbekannt.lyx" <<'EOL'
import std.io;
import std.string;
fn main(): int64 {
  var f: pchar := "%z"c;
  var r: pchar := StrFormat(f, 1, 0, 0, 0, 0);
  PrintStrLn(r);
  return 0;
}
EOL
cat > "$T/gueltig.lyx" <<'EOL'
import std.io;
import std.string;
fn main(): int64 {
  var f: pchar := "%d|%s|%x|%08x|%%"c;
  var r: pchar := StrFormat(f, 42, "ab" as int64, 255, 4096, 0);
  PrintStrLn(r);
  return 0;
}
EOL
"$LYXC" --std-path="$REPO" "$T/unbekannt.lyx" -o "$T/unbekannt" > "$T/l1.log" 2>&1 || { echo "FAIL unbekannt.lyx uebersetzt nicht"; exit 1; }
"$LYXC" --std-path="$REPO" "$T/gueltig.lyx" -o "$T/gueltig" > "$T/l2.log" 2>&1 || { echo "FAIL gueltig.lyx uebersetzt nicht"; exit 1; }

out=$( ( ulimit -c 0; timeout 60 "$T/unbekannt" ) 2>&1 ); rc=$?
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q "unbekannter Spezifizierer" && ! printf '%s' "$out" | grep -q -- '%z$'; then
  pr ok "Laufzeitformat \"%z\": Abbruch rc=$rc mit Meldung, kein stiller Text"
else
  pr no "Laufzeitformat \"%z\": rc=$rc, Ausgabe \"$out\" (vorher: stiller Text, rc 0)"
fi

got=$( ( ulimit -c 0; timeout 60 "$T/gueltig" ) 2>&1 ); rc=$?
[ "$rc" = 0 ] && [ "$got" = "42|ab|ff|00001000|%" ] && pr ok "gueltige Spezifizierer: exakt \"42|ab|ff|00001000|%\"" \
  || pr no "gueltige Spezifizierer: rc=$rc, Ausgabe \"$got\""

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: StrFormat laut bei unbekanntem Spezifizierer (#3244)"
