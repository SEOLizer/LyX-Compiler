#!/usr/bin/env bash
# tests/devbau_4151_test.sh -- #4151 Schritt 4: tools/devbau.sh verwendet die
# Unit nur, solange ihre Importhuelle unveraendert ist, und liefert denselben
# Compiler wie der Quellbau. Arbeitet auf einer Kopie des Baums.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: $2"; FAIL=1; }
cp -r "$ROOT/src" "$ROOT/std" "$ROOT/data" "$TMP/"; mkdir "$TMP/tools"; cp "$ROOT/tools/devbau.sh" "$TMP/tools/"
cd "$TMP" || exit 1
bau() { LYXC="$LYXC" timeout 600 bash tools/devbau.sh "$TMP/$1" > "$1.log" 2>&1 || nok "$1" "$(tail -3 "$1.log")"; }
erwarte() { grep -q "devbau: $2" "$1.log" && ! grep -q 'aus den Quellen' "$1.log" && ok "$1" || nok "$1" "$(grep devbau "$1.log")"; }
bau erst;   erwarte erst "Unit neu gebaut"
"$LYXC" src/lyxc.lyx -o voll > voll.log 2>&1 || nok quellbau "$(tail -3 voll.log)"
./erst src/lyxc.lyx -o a > a.log 2>&1; ./voll src/lyxc.lyx -o b > b.log 2>&1
cmp -s a b && ok gleiches_erzeugnis || nok gleiches_erzeugnis "Unit-Bau und Quellbau uebersetzen verschieden"
echo "// ausserhalb der Huelle" >> src/lyxc.lyx
bau zweit;  erwarte zweit "Unit wiederverwendet"
echo "// in der Huelle" >> src/codegen_x86.lyx
bau dritt;  erwarte dritt "Unit neu gebaut"
dep="$(sed -nE 's/^import (src\.[A-Za-z0-9_.]+).*/\1/p' src/codegen_x86.lyx | head -1 | tr . /).lyx"
echo "// Abhaengigkeit" >> "$dep"
bau viert;  erwarte viert "Unit neu gebaut"
# ungueltiger Eintrag: Quellbau statt Abbruch, danach wieder ein Compiler
for f in build/devbau/units/*.lyu; do truncate -s 100 "$f"; done
bau fuenft
grep -q 'aus den Quellen' fuenft.log && ./fuenft src/lyxc.lyx -o c > c.log 2>&1 && ok kaputter_eintrag || nok kaputter_eintrag "$(grep devbau fuenft.log)"
[ $FAIL = 0 ] && echo "ALL PASS"
exit $FAIL
