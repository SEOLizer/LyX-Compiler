#!/usr/bin/env bash
# tests/rt_falsch_3013_test.sh -- falsches Teilen, Versuchsanordnung und Feldhelfer (#3013).
#
# Abnahme (Issue #3013):
#   1. Korrektheit: Summe N*ITER in beiden Anordnungen (die Arbeit ist richtig)
#   2. Am Erzeugnis: alle Feldplaetze liegen an Zeilengrenzen (ausgerichtet=N/N);
#      dicht liegen sie NICHT alle an Grenzen (sonst misst die Anordnung nichts)
#   3. Gegenprobe: mit 1 Arbeiter kein Unterschied (Verhaeltnis 0,85 .. 1,15)
#   4. Wirkung waechst mit der Arbeiterzahl: Verhaeltnis dicht/zeile bei N=8 >= 1,5
#      (verschachtelte A/B-Runden, Median von 7, taskset in physischer Reihenfolge)
# Nicht hier: Takte statt Millisekunden, Skalierungsreihe des Pools nach der Umstellung
# (Messlauf auf ruhiger Maschine, siehe Commit-Text).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

PROBE="$TMP/probe"
if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_falsch_3013_probe.lyx" -o "$PROBE" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
wert() { sed -n "s/^$1=\(.*\)/\1/p" | head -1; }

# 1./2. Korrektheit und Ausrichtung am Erzeugnis
for N in 1 4 8; do
  Z="$("$PROBE" "$N" zeile 50000)"
  S="$(printf '%s\n' "$Z" | wert summe)"; A="$(printf '%s\n' "$Z" | wert ausgerichtet)"
  if [ "$S" = "$((N*50000))" ] && [ "$A" = "$N/$N" ]; then ok "zeile N=$N: Summe $S, ausgerichtet $A"
  else nok "zeile N=$N: summe=$S (erwartet $((N*50000))) ausgerichtet=$A"; fi
done
D="$("$PROBE" 8 dicht 50000)"
DA="$(printf '%s\n' "$D" | wert ausgerichtet)"; DS="$(printf '%s\n' "$D" | wert summe)"
if [ "$DS" = "400000" ] && [ "${DA%%/*}" -lt 8 ]; then ok "dicht N=8: Summe 400000, nur $DA an Zeilengrenzen (Anordnung trifft den Fall)"
else nok "dicht N=8: summe=$DS ausgerichtet=$DA -- Anordnung erzeugt das Teilen nicht"; fi

# 3./4. Verhaeltnis dicht/zeile in verschachtelten Runden
ORD="0 1 2 3 4 5 6 7"
ZEIT_AB() { # N -> "dicht_ms zeile_ms" (Median von 7 Runden)
  local n="$1" cpus rounds d z r s e
  cpus="$(echo $ORD | tr ' ' '\n' | head -n "$n" | paste -sd, -)"
  : > "$TMP/d_$n"; : > "$TMP/z_$n"
  for r in 1 2 3 4 5 6 7; do
    for art in dicht zeile; do
      s=$(date +%s%N); taskset -c "$cpus" "$PROBE" "$n" "$art" 20000000 >/dev/null; e=$(date +%s%N)
      if [ "$art" = dicht ]; then echo $(( (e-s)/1000000 )) >> "$TMP/d_$n"; else echo $(( (e-s)/1000000 )) >> "$TMP/z_$n"; fi
    done
  done
  med() { sort -n | awk '{v[NR]=$1} END {print v[int((NR+1)/2)]}'; }
  echo "$(med < "$TMP/d_$n") $(med < "$TMP/z_$n")"
}
read -r D1 Z1 <<< "$(ZEIT_AB 1)"
R1=$(awk -v a="$D1" -v b="$Z1" 'BEGIN { printf "%.2f", a / b }')
if awk -v r="$R1" 'BEGIN { exit !(r >= 0.85 && r <= 1.15) }'; then ok "Gegenprobe N=1: dicht/zeile = $R1 (kein Unterschied mit einem Arbeiter)"
else nok "Gegenprobe N=1: dicht/zeile = $R1 -- Unterschied ohne Teilen"; fi

read -r D8 Z8 <<< "$(ZEIT_AB 8)"
R8=$(awk -v a="$D8" -v b="$Z8" 'BEGIN { printf "%.2f", a / b }')
if awk -v r="$R8" 'BEGIN { exit !(r >= 1.5) }'; then ok "Wirkung N=8: dicht ${D8} ms gegen zeile ${Z8} ms, Verhaeltnis $R8 (Grenze 1,5)"
else nok "Wirkung N=8: dicht ${D8} ms gegen zeile ${Z8} ms, Verhaeltnis $R8 -- kein Teilen-Effekt"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
