#!/usr/bin/env bash
# tests/skalierung_3018_test.sh -- Skalierungswerkzeug (#3018).
#
# Zeiturteil: gehoert in tests/liste-seriell.txt (feste Kernzahl, kein
# Nebenlauf). Geprueft wird die WIRKUNG des Werkzeugs, nicht das Vorhandensein:
#   1. Die Reihe laeuft durch und liefert je N eine Zeile mit Median/Streuung.
#   2. Die Pruefsumme der Arbeitslast haengt von der Arbeit ab (Negativkontrolle:
#      W=1000 und W=1001 duerfen nicht dieselbe xor= liefern). Sonst waere die
#      Gleichheitspruefuebe ueber N eine Konstante und taete nichts.
#   3. Die Gleichheit ueber N selbst: xor= ist fuer N=1,2,4 identisch.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

AUS="$(SKAL_LAEUFE=3 SKAL_W="200000" SKAL_N="1 2 4" LYXC="$LYXC" "$ROOT/tools/skalierung.sh" 2>&1)"
RC=$?
ZEILEN="$(printf '%s\n' "$AUS" | grep -c "^200000[[:space:]]")"
if [ "$RC" -eq 0 ]; then ok "Reihe laeuft durch, Pruefsumme fuer N=1,2,4 gleich (rc 0)"
else nok "Reihe rc=$RC: $(printf '%s\n' "$AUS" | tail -2 | tr '\n' ' ')"; fi
if [ "$ZEILEN" -eq 3 ]; then ok "drei Zeilen (je N eine) mit Median"
else nok "erwartet 3 Zeilen, gefunden $ZEILEN"; fi

X1="$("$ROOT/build/skalierung/last" 1 1000 | sed -n 's/^xor=\([0-9-]*\).*/\1/p')"
X2="$("$ROOT/build/skalierung/last" 1 1001 | sed -n 's/^xor=\([0-9-]*\).*/\1/p')"
if [ -n "$X1" ] && [ "$X1" != "$X2" ]; then ok "Negativkontrolle: andere Arbeit ergibt andere Pruefsumme ($X1 != $X2)"
else nok "Pruefsumme haengt nicht von der Arbeit ab (W=1000: '$X1', W=1001: '$X2')"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
