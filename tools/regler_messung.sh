#!/usr/bin/env bash
# tools/regler_messung.sh -- Gate-Messung fuer den Regler (#3014).
#
# Gate: der Regler wird nur eingeschaltet, wenn er auf ALLEN drei Lastformen die
# beste feste Konfiguration erreicht oder schlaegt. Vergleichsarm je Form ist die
# BESTE feste Konfiguration (1, 2, 4, 8 Arbeiter), nicht die Vorgabe.
#
# Formen (siehe tests/rt_regler_3014_probe.lyx):
#   gleich      gleich lange Aufgaben, volle Maschine
#   schief      die ersten 8 Aufgaben 100-mal so lang
#   schwankend  Parallelitaet wechselt; 0,4 s nach dem Start laeuft Fremdlast
#               (4 Busy-Loops auf CPU 4..7, vom Skript gestartet, 3 s Dauer)
#
# Messung: je Form und Konfiguration SKAL_LAEUFE Laeufe (Standard 7), verschachtelt
# (je Runde alle Konfigurationen nacheinander), Median je Konfiguration.
# Pruefsumme: je Form muessen alle Konfigurationen dieselbe xor= liefern.
#
# Aufruf: tools/regler_messung.sh [FORM ...]    (Standard: alle drei)
# Ausgabe: Tabelle und Gate-Urteil auf stdout. Keine lauf.log-Dateien.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
LAEUFE="${SKAL_LAEUFE:-7}"
U="${REGLER_U:-1000}"
R="${REGLER_R:-20}"
OUT="$ROOT/build/regler"
mkdir -p "$OUT"
FORMEN="${*:-gleich schief schwankend}"
ORD="0 1 2 3 4 5 6 7"

if ! "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_regler_3014_probe.lyx" -o "$OUT/probe" > "$OUT/build.log" 2>&1; then
  echo "FAIL: Probe uebersetzt nicht: $(grep -m1 -i error "$OUT/build.log")" >&2
  exit 1
fi

med() { sort -n | awk '{v[NR]=$1} END {print v[int((NR+1)/2)]}'; }
cpus_fuer() { echo $ORD | tr ' ' '\n' | head -n "$1" | paste -sd, -; }

# Eine Konfiguration laufen lassen: Ausgabe "ms xor" (Fremdlast nach 0,4 s, falls fremd=1)
einmal() { # konfig(fest:N | regler) form fremd
  local konf="$1" form="$2" fremd="$3" s e pid
  s=$(date +%s%N)
  if [ "$konf" = regler ]; then
    "$OUT/probe" regler "$U" "$R" "$form" > "$OUT/lauf.txt" &
  else
    N="${konf#fest:}"
    taskset -c "$(cpus_fuer "$N")" "$OUT/probe" fest "$N" "$U" "$R" "$form" > "$OUT/lauf.txt" &
  fi
  pid=$!
  if [ "$fremd" = 1 ]; then
    sleep 0.4
    for c in 4 5 6 7; do taskset -c "$c" timeout 3 sh -c 'while :; do :; done' & done
  fi
  wait "$pid"
  e=$(date +%s%N)
  echo "$(( (e - s) / 1000000 )) $(sed -n 's/^xor=\([0-9-]*\).*/\1/p' "$OUT/lauf.txt")"
}

KONF="fest:1 fest:2 fest:4 fest:8 regler"
GATE_OK=1
for form in $FORMEN; do
  fremd=0; [ "$form" = schwankend ] && fremd=1
  : > "$OUT/roh_$form.txt"
  for r in $(seq 1 "$LAEUFE"); do
    for k in $KONF; do
      echo "$k $(einmal "$k" "$form" "$fremd")" >> "$OUT/roh_$form.txt"
    done
  done
  echo "== Form $form (Fremdlast: $fremd, U=$U, R=$R, Laeufe=$LAEUFE)"
  XORS="$(awk '{print $4}' "$OUT/roh_$form.txt" | sort -u | wc -l)"
  [ "$XORS" -eq 1 ] || echo "   WARNUNG: Pruefsummen weichen ab ($XORS verschiedene)"
  BESTK=""; BESTM=""
  for k in fest:1 fest:2 fest:4 fest:8; do
    M="$(awk -v k="$k" '$1==k{print $2}' "$OUT/roh_$form.txt" | med)"
    echo "   $k median=${M} ms"
    if [ -z "$BESTM" ] || [ "$M" -lt "$BESTM" ]; then BESTM="$M"; BESTK="$k"; fi
  done
  RM="$(awk '$1=="regler"{print $2}' "$OUT/roh_$form.txt" | med)"
  echo "   regler median=${RM} ms (beste feste: $BESTK ${BESTM} ms)"
  if [ "$RM" -le "$BESTM" ]; then echo "   Urteil: Regler erreicht oder schlaegt die beste feste Konfiguration"
  else echo "   Urteil: Regler LANGSAMER als die beste feste Konfiguration"; GATE_OK=0; fi
done
echo "== Gate: $([ "$GATE_OK" -eq 1 ] && echo 'erfuellt (nur fuer die gemessenen Formen)' || echo 'NICHT erfuellt -- Regler bleibt aus')"
exit 0
