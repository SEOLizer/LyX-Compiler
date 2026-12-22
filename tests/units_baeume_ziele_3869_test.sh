#!/usr/bin/env bash
# tests/units_baeume_ziele_3869_test.sh -- #3869: jedes --target=, das der
# units-baeume-Zweig des Makefile uebergibt, nimmt der Compiler an.
# Vorher: arm_cm -> `arm-cm`, xtensa -> `xtensa`: "unbekanntes Ziel", der Baum
# entstand nie. Die Namen kommen aus dem Makefile, nicht aus dieser Datei
# (sonst pruefte der Test seine eigene Liste); die Gegenprobe zeigt, dass der
# Compiler einen unbekannten Namen weiterhin abweist.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
echo 'fn main(): int64 { return 0; }' > "$TMP/m.lyx"
ziele="$(sed -n '/^units-baeume:/,/^precompile-units:/p' "$ROOT/Makefile" | grep -oE 'z="--target=[^"]+"' | sed 's/z="--target=//; s/"$//')"
[ -n "$ziele" ] || { nok "keine --target-Namen im Makefile gefunden"; echo "Ergebnis: $PASS PASS, $FAIL FAIL"; exit 1; }
for z in $ziele; do
  "$LYXC" --target="$z" "$TMP/m.lyx" -o "$TMP/m.out" >"$TMP/log" 2>&1
  if grep -q "unbekanntes Ziel" "$TMP/log"; then nok "--target=$z: unbekanntes Ziel"; else ok "--target=$z wird angenommen"; fi
done
"$LYXC" --target=gibt-es-nicht "$TMP/m.lyx" -o "$TMP/m.out" >"$TMP/log" 2>&1
if grep -q "unbekanntes Ziel" "$TMP/log"; then ok "unbekannter Name wird weiter abgewiesen"; else nok "unbekannter Name nicht abgewiesen"; fi
echo; echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
