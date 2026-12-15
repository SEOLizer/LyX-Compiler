#!/usr/bin/env bash
# tools/skalierung.sh — Skalierungsreihe fuer Nebenlaeufigkeit (#3018).
#
# Statt eines Paares "seriell gegen parallel" fuehrt das Werkzeug dieselbe
# Gesamtarbeit auf N = 1, 2, 4, 8 Arbeitern durch, ueber mehrere Eingabegroessen
# W. Ausgegeben wird pro (W, N): Median, Minimum, Maximum, Streuung (Max-Min
# relativ zum Median), Beschleunigung gegen N=1 und Effizienz (Beschl./N).
#
# Bedingungen, die jede Zahl erfuellt:
#   - taskset-Pinning: N Arbeiter laufen auf den ersten N logischen CPUs in der
#     Reihenfolge "erst je ein Thread pro physischem Kern, dann die SMT-Geschwister".
#     So schiebt eine Reihe nicht zwei Arbeiter auf dieselben Geschwister.
#   - Median ueber SKAL_LAEUFE Laeufe (Standard 11).
#   - Rauschboden: jede Konfiguration laeuft zweimal als unabhaengige Serie
#     (A/A). Die Differenz der beiden Mediane ist der Rauschboden dieser
#     Maschine; eine Beschleunigung darunter ist keine Aussage.
#   - Ergebnis-Pruefung: die Pruefsumme xor= ist fuer jedes N gleich (Lauf
#     bricht rot ab, wenn nicht). Eine schnellere Reihe mit falschem Ergebnis
#     zaehlt nicht.
#
# Aufruf:   tools/skalierung.sh                 (Standardgroessen)
#           SKAL_W="1000000 10000000" SKAL_LAEUFE=5 tools/skalierung.sh
# Ausgabe:  stdout. Nichts wird nach lauf.log geschrieben (versioniert).
#
# Bekannte Grenzen (nicht gemessen, nicht behauptet):
#   - Takte statt Wanduhr sind hier nicht gemessen: Wanduhr in ms, Mittel ueber
#     den Median. Takte ueber perf wuerden die Maschine bremsen, nicht helfen.
#   - Auf einer Maschine mit weniger als 8 logischen CPUs bricht die Reihe ab.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
LAEUFE="${SKAL_LAEUFE:-11}"
WS="${SKAL_W:-1000000 10000000 30000000 100000000}"
NS="${SKAL_N:-1 2 4 8}"
OUT="$ROOT/build/skalierung"
mkdir -p "$OUT"

if ! "$LYXC" --std-path="$ROOT" "$ROOT/tools/skalierung_last.lyx" -o "$OUT/last" > "$OUT/build.log" 2>&1; then
  echo "FAIL: Arbeitslast uebersetzt nicht: $(grep -m1 -i error "$OUT/build.log")" >&2
  exit 1
fi

# Logische CPUs: erst je ein Thread pro physischem Kern, dann die Geschwister.
ORDNUNG="$(lscpu -p=CPU,CORE --online 2>/dev/null | grep -v '^#' | sort -t, -k2,2n -k1,1n |
  awk -F, '{ if (!($2 in s)) { s[$2]=1; print $1 } else { rest[++r]=$1 } } END { for (i=1;i<=r;i++) print rest[i] }')"
if [ -z "$ORDNUNG" ]; then
  echo "FAIL: lscpu liefert keine Kernliste" >&2
  exit 1
fi
MAXN="$(printf '%s\n' "$ORDNUNG" | wc -l)"

# Eine Laufzeit in Millisekunden (Wanduhr) und die Pruefsumme.
einmal() { # $1=N $2=W -> setzt MS und XOR
  local cpus t0 t1 out
  cpus="$(printf '%s\n' "$ORDNUNG" | head -n "$1" | paste -sd, -)"
  t0=$(date +%s%N)
  out="$(taskset -c "$cpus" "$OUT/last" "$1" "$2")"
  t1=$(date +%s%N)
  MS=$(awk -v a="$t0" -v b="$t1" 'BEGIN { printf "%.3f", (b - a) / 1000000 }')
  XOR="$(printf '%s\n' "$out" | sed -n 's/^xor=\([0-9-]*\).*/\1/p')"
}

# Median, Minimum, Maximum einer Werteliste (eine Zahl je Zeile).
statistik() { sort -g | awk '{ v[NR]=$1 } END { printf "%s %s %s", v[int((NR+1)/2)], v[1], v[NR] }'; }

FEHLER=0
printf 'W\tN\tmedian_ms\tmin_ms\tmax_ms\tstreuung_pct\tbeschl\teffizienz\trausch_pct\n'
for W in $WS; do
  BASIS_MED=""
  REF_XOR=""
  for N in $NS; do
    if [ "$N" -gt "$MAXN" ]; then
      echo "# N=$N uebersprungen: nur $MAXN logische CPUs online" >&2
      continue
    fi
    # Serie A und B, jeweils LAEUFE Laeufe, verschachtelt gegen Drift.
    : > "$OUT/serie_a.txt"; : > "$OUT/serie_b.txt"
    for i in $(seq 1 "$LAEUFE"); do
      einmal "$N" "$W"; echo "$MS" >> "$OUT/serie_a.txt"
      if [ -z "$REF_XOR" ]; then REF_XOR="$XOR"; fi
      if [ "$XOR" != "$REF_XOR" ]; then
        echo "FAIL: W=$W N=$N xor=$XOR weicht von $REF_XOR ab" >&2; FEHLER=1
      fi
      einmal "$N" "$W"; echo "$MS" >> "$OUT/serie_b.txt"
    done
    read -r MED MIN MAX <<< "$(statistik < "$OUT/serie_a.txt")"
    read -r MEDB _ _ <<< "$(statistik < "$OUT/serie_b.txt")"
    STREU=$(awk -v a="$MIN" -v b="$MAX" -v m="$MED" 'BEGIN { printf "%.1f", (b - a) / m * 100 }')
    RAUSCH=$(awk -v a="$MED" -v b="$MEDB" 'BEGIN { d = a - b; if (d < 0) d = -d; printf "%.1f", d / a * 100 }')
    if [ -z "$BASIS_MED" ]; then BASIS_MED="$MED"; fi
    BESCHL=$(awk -v b="$BASIS_MED" -v m="$MED" 'BEGIN { printf "%.2f", b / m }')
    EFF=$(awk -v s="$BESCHL" -v n="$N" 'BEGIN { printf "%.2f", s / n }')
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$W" "$N" "$MED" "$MIN" "$MAX" "$STREU" "$BESCHL" "$EFF" "$RAUSCH"
  done
done
exit "$FEHLER"
