#!/usr/bin/env bash
# tools/regler_messung.sh -- Gate-Messung fuer den Regler (#3014).
#
# Gate: der Regler wird nur eingeschaltet, wenn er auf ALLEN drei Lastformen die
# beste feste Konfiguration erreicht oder schlaegt. Vergleichsarm je Form ist die
# BESTE feste Konfiguration (1, 2, 4, 8 Arbeiter, soweit die Maschine sie hat),
# nicht die Vorgabe.
#
# Urteil ("erreicht"): median(Regler) <= median(beste feste) + RAUSCH. RAUSCH ist die
# Spannweite der mittleren 60 % der Laeufe der besten festen Konfiguration (ohne Ausreisser
# an beiden Enden, Begruendung in tools/rt_abnahme.sh). Unter dieser Streuung ist keine Aussage.
# LAST: loadavg (1 min) ueber RT_LAST_MAX (Standard 0,25 je CPU) -> NICHT MESSBAR (rc 2).
#
# Exit-Codes (eindeutig):
#   0  GATE GRUEN   alle gemessenen Formen erreicht, Pruefsummen gleich
#   1  GATE ROT     mindestens eine Form langsamer ueber dem Rauschen, ODER
#                   eine Pruefsumme weicht ab (Ergebnis falsch)
#   2  NICHT MESSBAR  weniger als 8 logische CPUs online (Regler laeuft mit 8 Arbeitern),
#                   Last zu hoch, oder die Probe laesst sich nicht uebersetzen
#
# Formen (siehe tests/rt_regler_3014_probe.lyx):
#   gleich      gleich lange Aufgaben, volle Maschine
#   schief      die ersten 8 Aufgaben 100-mal so lang
#   schwankend  Parallelitaet wechselt; 0,4 s nach dem Start laeuft Fremdlast
#               (Busy-Loops auf der zweiten Haelfte der CPUs, 3 s Dauer)
#
# Aufruf: tools/regler_messung.sh [FORM ...]    (Standard: alle drei)
# Umgebung: SKAL_LAEUFE (Standard 11, Minimum 11), REGLER_U, REGLER_R
# Ausgabe: Tabelle und Urteil auf stdout. Keine lauf.log-Dateien.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
LAEUFE="${SKAL_LAEUFE:-11}"
if [ "$LAEUFE" -lt 11 ]; then echo "FEHLER: SKAL_LAEUFE=$LAEUFE, mindestens 11 verlangt" >&2; exit 2; fi
U="${REGLER_U:-1000}"
R="${REGLER_R:-20}"
OUT="$ROOT/build/regler"
mkdir -p "$OUT"
FORMEN="${*:-gleich schief schwankend}"

# Logische CPUs: erst je ein Thread pro physischem Kern, dann die Geschwister (wie skalierung.sh).
ORDNUNG="$(lscpu -p=CPU,CORE --online 2>/dev/null | grep -v '^#' | sort -t, -k2,2n -k1,1n |
  awk -F, '{ if (!($2 in s)) { s[$2]=1; print $1 } else { rest[++r]=$1 } } END { for (i=1;i<=r;i++) print rest[i] }')"
MAXN="$(printf '%s\n' "$ORDNUNG" | grep -c .)"
if [ "${RT_LAST_PRUEFEN:-1}" != 0 ]; then
  LAST_MAX="${RT_LAST_MAX:-$(awk -v c="$MAXN" 'BEGIN { printf "%.2f", c * 0.25 }')}"
  if awk -v l="$(last1)" -v m="$LAST_MAX" 'BEGIN { exit !(l > m) }'; then
    echo "NICHT MESSBAR: fremde Last (belegte CPUs, 1 s) $(last1) > $LAST_MAX: andere Last auf der Maschine, Gate ausgesetzt"
    exit 2
  fi
fi
if [ "$MAXN" -lt 8 ]; then
  echo "NICHT MESSBAR: $MAXN logische CPUs online, der Regler-Pool braucht 8 (Gate nicht entscheidbar)"
  exit 2
fi
ORD="$(printf '%s\n' "$ORDNUNG" | head -n 8 | paste -sd' ' -)"
FREMD_CPUS="$(printf '%s\n' "$ORDNUNG" | tail -n +$(( MAXN / 2 + 1 )))"

if [ -n "${REGLER_PROBE_BIN:-}" ]; then
  # Test-Naht: eine Attrappe statt der Probe (nur tests/regler_gate_3014_test.sh)
  cp "$REGLER_PROBE_BIN" "$OUT/probe"
elif ! "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_regler_3014_probe.lyx" -o "$OUT/probe" > "$OUT/build.log" 2>&1; then
  echo "NICHT MESSBAR: Probe uebersetzt nicht: $(grep -m1 -i error "$OUT/build.log")"
  exit 2
fi

med() { sort -n | awk '{v[NR]=$1} END {print v[int((NR+1)/2)]}'; }
# Rauschen = Spannweite der mittleren 60 % (ohne unterstes und oberstes Fuenftel), siehe rt_abnahme.sh
rausch() { sort -n | awk '{v[NR]=$1} END { if (NR < 2) { print 0; exit }
  lo = int(NR * 0.2) + 1; hi = NR - int(NR * 0.2); print v[hi] - v[lo] }'; }
last1() { # fremde Last: belegte CPUs in 1 s aus /proc/stat (loadavg enthaelt die EIGENE Last der Vorlaeufe und gab "nicht messbar" auf ruhiger Maschine)
  local a b; a="$(awk 'NR==1 { t=0; for (i=2;i<=NF;i++) t+=$i; print t, $5+$6 }' /proc/stat)"; sleep 1
  b="$(awk 'NR==1 { t=0; for (i=2;i<=NF;i++) t+=$i; print t, $5+$6 }' /proc/stat)"
  awk -v a="$a" -v b="$b" -v c="$(nproc --all)" 'BEGIN { split(a, x, " "); split(b, y, " "); dt = y[1]-x[1]; if (dt <= 0) { print 0; exit } printf "%.2f", (1 - (y[2]-x[2])/dt) * c }'
}
cpus_fuer() { echo $ORD | tr ' ' '\n' | head -n "$1" | paste -sd, -; }

# Eine Konfiguration laufen lassen: Ausgabe "ms xor" (Fremdlast nach 0,4 s, falls fremd=1)
einmal() { # konfig(fest:N | regler) form fremd
  local konf="$1" form="$2" fremd="$3" s e pid c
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
    for c in $FREMD_CPUS; do timeout 3 taskset -c "$c" sh -c 'while :; do :; done' & done
  fi
  wait "$pid"
  e=$(date +%s%N)
  echo "$(( (e - s) / 1000000 )) $(sed -n 's/^xor=\([0-9-]*\).*/\1/p' "$OUT/lauf.txt")"
}

KONF="fest:1 fest:2 fest:4 fest:8 regler"
GATE=GRUEN
FEHLER=0
for form in $FORMEN; do
  fremd=0; [ "$form" = schwankend ] && fremd=1
  : > "$OUT/roh_$form.txt"
  for r in $(seq 1 "$LAEUFE"); do
    for k in $KONF; do
      echo "$k $(einmal "$k" "$form" "$fremd")" >> "$OUT/roh_$form.txt"
    done
  done
  echo "== Form $form (Fremdlast: $fremd, U=$U, R=$R, Laeufe=$LAEUFE)"
  XORS="$(awk '{print $3}' "$OUT/roh_$form.txt" | sort -u | wc -l)"
  if [ "$XORS" -ne 1 ]; then echo "   FAIL: Pruefsummen weichen ab ($XORS verschiedene) -- Ergebnis falsch"; FEHLER=1; fi
  BESTK=""; BESTM=""; BESTR=""
  for k in fest:1 fest:2 fest:4 fest:8; do
    M="$(awk -v k="$k" '$1==k{print $2}' "$OUT/roh_$form.txt" | med)"
    echo "   $k median=${M} ms"
    if [ -z "$BESTM" ] || [ "$M" -lt "$BESTM" ]; then
      BESTM="$M"; BESTK="$k"
      BESTR="$(awk -v k="$k" '$1==k{print $2}' "$OUT/roh_$form.txt" | rausch)"
    fi
  done
  RM="$(awk '$1=="regler"{print $2}' "$OUT/roh_$form.txt" | med)"
  echo "   regler median=${RM} ms (beste feste: $BESTK ${BESTM} ms, Rauschen ${BESTR} ms)"
  if [ "$RM" -le $(( BESTM + BESTR )) ]; then
    echo "   Urteil: Regler erreicht die beste feste Konfiguration (innerhalb Rauschen)"
  else
    echo "   Urteil: Regler LANGSAMER als die beste feste Konfiguration ueber dem Rauschen"
    GATE=ROT
  fi
done
if [ "$FEHLER" -ne 0 ]; then GATE=ROT; fi
echo "== Gate: $GATE (Formen: $FORMEN)"
if [ "$GATE" = GRUEN ]; then exit 0; fi
exit 1
