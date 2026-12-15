#!/usr/bin/env bash
# tests/rt_regler_stell_3014_test.sh -- Entscheidungsregel des Reglers (#3014), deterministisch.
#
# Das Lastmodell sind die Eingaben selbst (Rueckstau, Auslastung, Druck, Stufen): keine
# Fremdlast, keine Zeit. Erwartet werden die Stellgroessen, von Hand gerechnet, in beide
# Richtungen (hoch, runter) und an den Grenzen (1 Arbeiter, Korn 0..3, Budget 0..3, max).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_regler_stell_3014_probe.lyx" -o "$TMP/p" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "uebersetzt"
AUS="$(timeout 20 "$TMP/p" 2>&1)"

# fall a k b  (von Hand gerechnet, siehe Kommentare in der Probe)
pruefe() {
  local n="$1" ea="$2" ek="$3" eb="$4" name="$5"
  local zeile; zeile="$(printf '%s\n' "$AUS" | grep "^fall=$n ")"
  if [ "$zeile" = "fall=$n a=$ea k=$ek b=$eb" ]; then ok "$name: a=$ea k=$ek b=$eb"
  else nok "$name: '$zeile', erwartet a=$ea k=$ek b=$eb"; fi
}
pruefe 1 3 1 0 "hoch: Rueckstau und volle Auslastung -> +1 Arbeiter, +1 Korn"
pruefe 2 3 1 0 "runter: leere Schlange, Auslastung 30 -> -1 Arbeiter, -1 Korn"
pruefe 3 8 3 0 "Obergrenzen: max=8 erreicht, Korn 3 bleibt"
pruefe 4 1 0 0 "Untergrenzen: 1 Arbeiter, Korn 0"
pruefe 5 4 1 1 "Speicherdruck: Budget +1, Arbeiter und Korn stehen"
pruefe 6 4 1 1 "kein Druck: Budget -1 (2 -> 1)"
pruefe 7 4 0 0 "Affinitaet: 6 Arbeiter bei max 4 auf 4 gekappt"
pruefe 8 1 0 3 "Budget 3 bleibt bei Druck (Obergrenze), Arbeiter -1"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
