#!/usr/bin/env bash
# tests/fuzz_parser_3496_test.sh — #3496: fester Lauf von tools/fuzz_parser.sh
# (feste Sonden, 150 Mutationen ab Startwert 1) und Gegenproben: ein Compiler,
# der abstuerzt, haengt oder alles annimmt, MUSS rot werden.
# Langer Lauf: make fuzz-parser.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
export LYXC
F="$ROOT/tools/fuzz_parser.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if bash "$F" -n 150 -o "$ROOT/build/fuzz-parser" > "$TMP/lauf" 2>&1; then ok "$(tail -1 "$TMP/lauf")"
else no "Fuzzlauf"; cat "$TMP/lauf"; fi

# gegenprobe NAME RUMPF MUSTER — falscher Compiler, ein Mutationsfall.
gegenprobe() {
  printf '#!/bin/sh\n%s\n' "$2" > "$TMP/cc"; chmod +x "$TMP/cc"
  if LYXC="$TMP/cc" bash "$F" -n "${4:-1}" -t "${5:-10}" -o "$TMP/rot" > "$TMP/g" 2>&1 || ! grep -q "$3" "$TMP/g"; then
    no "Gegenprobe $1: $(tail -3 "$TMP/g")"; else ok "Gegenprobe $1"; fi
}
gegenprobe Signal 'kill -SEGV $$' 'FAIL fall-1: Frist oder Signal'
# -n 0: nur die festen Sonden, die erste haengt. Frist 1 s je Sonde; die anderen
# Gegenproben 10 s, sonst wird unter Last aus dem Signal eine Frist.
gegenprobe Haenger 'case "$(cat p.lyx)" in "") exec sleep 30;; esac; echo error; exit 1' 'FAIL leer: Frist' 0 1
gegenprobe "alles angenommen" 'exit 0' 'FAIL leer: angenommen'
# Ein markierter Befund deckt nur sein Symptom: Absturz auf dem Nullbyte ist rot,
# und eine behobene Sonde meldet die veraltete Markierung.
gegenprobe "Signal auf markierter Sonde" '[ "$(tr -cd "\000" < p.lyx | wc -c)" = 0 ] || kill -SEGV $$; echo error; exit 1' 'FAIL nullbyte: Signal' 0
# Kein fester Befund ist mehr markiert (#3492 behoben): Markierung in einer Kopie
# setzen, die neben dem Original liegt (ROOT haengt am Pfad).
M="$ROOT/tools/.fuzz_parser_marke.$$.sh"; trap 'rm -rf "$TMP" "$M"' EXIT
sed 's/sonde nullbyte$/sonde nullbyte "#0" angenommen/' "$F" > "$M"
F_ECHT="$F"; F="$M"
gegenprobe "veraltete Markierung" 'echo error; exit 1' 'FAIL nullbyte: Markierung #0 veraltet' 0
F="$F_ECHT"
gegenprobe "ohne Meldung" 'exit 1' 'keine Meldung'

# Gleicher Startwert, gleiche Eingabe.
printf '#!/bin/sh\ncat p.lyx >> "%s"\nexit 1\n' "$TMP/a" > "$TMP/cc"
env LYXC="$TMP/cc" bash "$F" -s 3 -n 6 -o "$TMP/rot" >/dev/null 2>&1; mv "$TMP/a" "$TMP/erste"
env LYXC="$TMP/cc" bash "$F" -s 3 -n 6 -o "$TMP/rot" >/dev/null 2>&1
if [ -s "$TMP/a" ] && cmp -s "$TMP/a" "$TMP/erste"; then ok "Startwert wiederholbar"; else no "Lauf nicht wiederholbar"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
