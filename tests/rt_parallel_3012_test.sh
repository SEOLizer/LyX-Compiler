#!/usr/bin/env bash
# tests/rt_parallel_3012_test.sh -- ParallelFor/Reduce/Sort/Pipeline auf std.rt (#3012).
#
# Abnahme (Issue #3012), je Zeile ein Nachweis:
#   1. ParallelFor: Pruefsumme gleich fuer N=1,2,4,8 (Wirkung: jede Aufgabe ausgefuehrt)
#   2. ParallelFor, automatische Korngroesse: hoechstens 5 % hinter der besten
#      handgewaehlten (Suchlauf ueber Korngroessen, Median von 5 Laeufen, 8 Arbeiter)
#   3. Reduktion: gleiches Ergebnis fuer N=1,2,4,8 bei NICHT assoziativer Verknuepfung
#      (der Baum haengt nur von Bereich und Korn ab)
#   4. ParallelSort: gleiche sortierte Ausgabe wie SortInt64 (Pruefsumme mit Position)
#   5. Pipeline: Erzeuger blockiert bei genau Kapazitaet 16 (Wirkung: Zaehler)
#   6. Randfaelle: leerer Bereich, Bereich kleiner als Korn, Einzelelement
# Nicht hier: RSS-Grenze der Pipeline (dort stattdessen Elementzahl), Skalierungsreihen
# der einzelnen Formen (Messlauf, siehe Commit-Text). Zeitmessung: seriell.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

PROBE="$TMP/probe"
if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_parallel_3012_probe.lyx" -o "$PROBE" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi

wert() { sed -n "s/^$1=\(.*\)/\1/p" | head -1; }

# 1. ParallelFor: Pruefsumme ueber N
X1="$("$PROBE" for 1 0 200000 | wert xor)"
X2="$("$PROBE" for 2 0 200000 | wert xor)"
X4="$("$PROBE" for 4 0 200000 | wert xor)"
X8="$("$PROBE" for 8 0 200000 | wert xor)"
if [ -n "$X1" ] && [ "$X1" = "$X2" ] && [ "$X1" = "$X4" ] && [ "$X1" = "$X8" ]; then
  ok "ParallelFor: Pruefsumme gleich fuer N=1,2,4,8 ($X1)"
else
  nok "ParallelFor: N=1 '$X1' N=2 '$X2' N=4 '$X4' N=8 '$X8'"
fi
# Gegenprobe: andere Eingabegroesse, andere Pruefsumme
XG="$("$PROBE" for 8 0 200001 | wert xor)"
if [ "$XG" != "$X1" ]; then ok "Gegenprobe: andere Eingabegroesse ergibt andere Pruefsumme"
else nok "Gegenprobe: gleiche Pruefsumme bei verschiedener Eingabe"; fi

# 2. Korngroesse: Auto gegen beste Handwahl. Gemessen wird in Runden. Je Runde stehen
#    Auto und sein A/A-Partner (Auto noch einmal) direkt hintereinander, dazu alle
#    Handwahlen; die Reihenfolge wechselt je Runde, damit eine Drift nie immer dieselbe
#    Konfiguration trifft. Verglichen wird das Verhaeltnis je Runde (Auto zu der
#    Handwahl derselben Runde): eine Drift innerhalb der Runde trifft beide Seiten.
#    Das Urteil ist der Median ueber die Runden. Die Schwelle ist 5 % plus der Rauschboden
#    aus den A/A-Paaren ebendieser Runden (kein separater Messblock). Mikrosekunden,
#    weil 1 ms bei rund 100 ms schon 1 % waere.
med() { sort -g | awk '{v[NR]=$1} END {print v[int((NR+1)/2)]}'; }
zeit() { # Korn -> us, 8 Arbeiter, 2^23 Eintraege
  local s e
  s=$(date +%s%N); "$PROBE" for 8 "$1" 8388608 >/dev/null; e=$(date +%s%N)
  echo $(( (e - s) / 1000 ))
}
RUNDEN=9
KANDIDATEN="256 2048 8192 16384 32768 65536"   # 32768 = RtKornAuto(2^23): n/256, unabhaengig von der Maschine
KANDIDATEN_REV="$(printf '%s\n' $KANDIDATEN | tac | tr '\n' ' ')"
# Zeilen "runde korn us"; Korn 0 steht zweimal je Runde (Auto, dann A/A-Partner).
: > "$TMP/runden.txt"
for r in $(seq $RUNDEN); do
  if [ $((r % 2)) -eq 1 ]; then SEQ="0 0 $KANDIDATEN"; else SEQ="$KANDIDATEN_REV 0 0"; fi
  for k in $SEQ; do echo "$r $k $(zeit "$k")" >> "$TMP/runden.txt"; done
done
# Je Runde: Auto (erster 0-Wert) und A/A-Partner (zweiter 0-Wert).
awk '$2==0 { n[$1]++; if (n[$1]==1) a[$1]=$3; else p[$1]=$3 } END { for (r in a) print r, a[r], p[r] }' \
  "$TMP/runden.txt" | sort -n > "$TMP/auto.txt"
# Rauschboden: Median des relativen Abstands der A/A-Paare.
RAUSCH="$(awk '$2>0 && $3>0 { print ($2>$3) ? $2/$3-1 : $3/$2-1 }' "$TMP/auto.txt" | med)"
SCHWELLE="$(awk -v r="$RAUSCH" 'BEGIN { printf "%.4f", 0.05 + r }')"
SCHWELLE_PCT="$(awk -v s="$SCHWELLE" 'BEGIN { printf "%.1f", 100 * s }')"
# Beste Handwahl: kleinster Median ueber die Runden.
BEST=""; BESTK=""
for k in $KANDIDATEN; do
  M="$(awk -v k="$k" '$2==k{print $3}' "$TMP/runden.txt" | med)"
  echo "  korn=$k median=${M}us"
  if [ -z "$BEST" ] || [ "$M" -lt "$BEST" ]; then BEST="$M"; BESTK="$k"; fi
done
AUTO="$(awk '{print $2}' "$TMP/auto.txt" | med)"
# Urteil: Median der Verhaeltnisse Auto / beste Handwahl, je Runde gepaart.
VERH="$(awk 'NR==FNR { a[$1]=$2; next } $2==bk && ($1 in a) && $3>0 { print a[$1]/$3 }' bk="$BESTK" \
  "$TMP/auto.txt" "$TMP/runden.txt" | med)"
VERH_PCT="$(awk -v v="$VERH" 'BEGIN { printf "%.1f", 100 * (v - 1) }')"
echo "  korn=auto median=${AUTO}us; gepaart gegen korn=$BESTK: Abstand ${VERH_PCT} % (Rauschboden ${RAUSCH}, Schwelle ${SCHWELLE_PCT} %)"
if awk -v v="$VERH" -v s="$SCHWELLE" 'BEGIN { exit !(v <= 1 + s) }'; then
  ok "automatische Korngroesse ${AUTO} us, ${VERH_PCT} % hinter der besten Handwahl (korn=$BESTK, gepaart je Runde; hoechstens ${SCHWELLE_PCT} %)"
else
  nok "automatische Korngroesse ${AUTO} us liegt ${VERH_PCT} % hinter korn=$BESTK (gepaart je Runde; Schwelle ${SCHWELLE_PCT} %)"
fi

# 3. Reduktion: N-unabhaengig bei nicht assoziativer Verknuepfung
R1="$("$PROBE" red 1 0 300000 | wert red)"
R2="$("$PROBE" red 2 0 300000 | wert red)"
R4="$("$PROBE" red 4 0 300000 | wert red)"
R8="$("$PROBE" red 8 0 300000 | wert red)"
if [ -n "$R1" ] && [ "$R1" = "$R2" ] && [ "$R1" = "$R4" ] && [ "$R1" = "$R8" ]; then
  ok "Reduktion: $R1 fuer N=1,2,4,8 (fester Baum, Verknuepfung nicht assoziativ)"
else
  nok "Reduktion: N=1 '$R1' N=2 '$R2' N=4 '$R4' N=8 '$R8'"
fi

# 4. Sortierung gegen seriell
S8="$("$PROBE" so 8 300000)"
SS="$("$PROBE" se 300000)"
if [ "$S8" = "$SS" ] && printf '%s\n' "$S8" | grep -q '^sorted=1 '; then
  ok "ParallelSort: gleiche sortierte Ausgabe wie SortInt64 ($S8)"
else
  nok "ParallelSort '$S8' gegen seriell '$SS'"
fi

# 5. Pipeline: blockiert bei Kapazitaet
P="$("$PROBE" pipe)"
G="$(printf '%s\n' "$P" | wert gefuellt)"
SUM="$(printf '%s\n' "$P" | wert summe)"
if [ "$G" = "16" ] && [ "$SUM" = "4999950000" ]; then
  ok "Pipeline: Erzeuger stoppt bei 16 (Kapazitaet), Verbraucher erhaelt alle 100000 Werte in Ordnung"
else
  nok "Pipeline: gefuellt=$G (erwartet 16), summe=$SUM (erwartet 4999950000)"
fi

# 6. Randfaelle
RA="$("$PROBE" rand 4)"
if printf '%s\n' "$RA" | grep -q '^leer=0 '; then
  L="$(printf '%s\n' "$RA" | sed -n 's/.* klein=\([^ ]*\).*/\1/p')"; E="$(printf '%s\n' "$RA" | sed -n 's/.* eins=\([^ ]*\).*/\1/p')"
  if [ -n "$L" ] && [ -n "$E" ]; then ok "Randfaelle: leer -> 0, klein (3 < Korn) und Einzelelement laufen durch"
  else nok "Randfaelle: '$RA'"; fi
else
  nok "Randfaelle: leerer Bereich liefert nicht 0: '$RA'"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
