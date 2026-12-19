#!/usr/bin/env bash
# tests/leere_datei_3614_test.sh -- #3614: eine leere, lesbare Quelldatei meldete
# "Cannot read input file". FileReadAll liefert fuer Laenge 0 dasselbe 0 wie fuer
# einen Lesefehler; lyxc behandelte beides als Lesefehler. Jetzt ist die leere
# Datei leerer Quelltext: die Meldung betrifft den fehlenden Einstieg (main),
# nicht die Datei. Gegenprobe: eine fehlende Datei meldet weiter "Cannot read".
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"; LYXC=$(realpath "$LYXC")
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null
cd "$T" || exit 1

: > leer.lyx
out=$("$LYXC" leer.lyx -o leer.bin 2>&1); rc=$?
if echo "$out" | grep -qF "Cannot read input file"; then nok leer "Lesefehler gemeldet statt Quelltext gelesen"
elif [ $rc -ne 0 ] && echo "$out" | grep -qF "undefined function 'main'"; then ok leer
else nok leer "rc=$rc"; fi

out=$("$LYXC" fehlt.lyx -o fehlt.bin 2>&1); rc=$?
if [ $rc -ne 0 ] && echo "$out" | grep -qF "Cannot read input file"; then ok fehlt
else nok fehlt "rc=$rc"; fi

echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
