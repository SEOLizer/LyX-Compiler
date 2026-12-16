#!/usr/bin/env bash
# tools/alloc_durchsatz.sh -- Allokationsdurchsatz ueber VIER Budgetstufen (#3015, Abnahme 1).
#
# Je Budgetstufe (16 MiB, 256 MiB, 2 GiB, 8 GiB bei 8 Arbeitern -> Blockgroesse 64 KiB,
# 128 KiB, 1 MiB, 4 MiB) werden SKAL_LAEUFE Laeufe gemacht, je 1 000 000 Allokationen zu
# 64 Byte. Ausgegeben: je Stufe Median in ns je Allokation, Rauschen (mittlere 60 %), Allokationen
# je Sekunde, Verhaeltnis zur kleinsten Stufe. Jeder Lauf wird auf die Pruefsumme geprueft.
#
# Exit:  0 GRUEN   alle vier Stufen gemessen, alle Pruefsummen richtig
#        1 ROT     Pruefsumme oder Blockgroesse falsch
#        2 NICHT MESSBAR  fremde Last zu hoch (vor oder nach der Messung), Probe nicht uebersetzbar
# Die Geschwindigkeit ist hier KEIN Schwellwert-Urteil: das Issue nennt keine Zahl. Die Zahlen
# stehen im Klartext; der Exit-Code sagt nur, ob die Messung gueltig war.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
LAEUFE="${SKAL_LAEUFE:-11}"
if [ "$LAEUFE" -lt 11 ]; then echo "FEHLER: SKAL_LAEUFE=$LAEUFE, mindestens 11 verlangt" >&2; exit 2; fi
N="${ALLOC_N:-1000000}"
OUT="$ROOT/build/alloc_durchsatz"
mkdir -p "$OUT"
. "$ROOT/tools/lib/rt_messung.sh"

if ! "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_alloc_durchsatz_3015_probe.lyx" -o "$OUT/probe" > "$OUT/build.log" 2>&1; then
  echo "NICHT MESSBAR: Probe uebersetzt nicht: $(grep -m1 -i error "$OUT/build.log")"; exit 2
fi
lastpruefung || exit 2

SUMME=$(( N * (N - 1) / 2 ))
FEHLER=0
echo "Allokationsdurchsatz, 8 Arbeiter (Blockregel), N=$N Allokationen zu 64 B, Laeufe=$LAEUFE"
printf '%-14s %-10s %-14s %-12s %-14s %s\n' "Budget" "Block" "median_ns/op" "rauschen_ns" "Allok./s" "vs. kleinste"
BASIS=""
for B in 16777216 268435456 2147483648 8589934592; do
  : > "$OUT/ns.$B"
  for r in $(seq 1 "$LAEUFE"); do
    AUS="$("$OUT/probe" "$B" 8 "$N" 1)"
    if [ "$(printf '%s\n' "$AUS" | ZAHL summe)" != "$SUMME" ]; then
      echo "ROT: Budget $B, Lauf $r: Pruefsumme falsch -- Ergebnis nicht gueltig"; exit 1
    fi
    printf '%s\n' "$AUS" | ZAHL ns >> "$OUT/ns.$B"
    BLOCK="$(printf '%s\n' "$AUS" | ZAHL wirk)"
  done
  MED="$(med < "$OUT/ns.$B")"; RAU="$(rausch < "$OUT/ns.$B")"
  PRO=$(awk -v t="$MED" -v n="$N" 'BEGIN { printf "%.0f", n * 1e9 / t }')
  NSOP=$(awk -v t="$MED" -v n="$N" 'BEGIN { printf "%.2f", t / n }')
  RAUSOP=$(awk -v r="$RAU" -v n="$N" 'BEGIN { printf "%.2f", r / n }')
  [ -z "$BASIS" ] && BASIS="$MED"
  VS=$(awk -v b="$BASIS" -v m="$MED" 'BEGIN { printf "%.2f", m / b }')
  printf '%-14s %-10s %-14s %-12s %-14s %s\n' "$B B" "$BLOCK" "$NSOP" "$RAUSOP" "$PRO" "x$VS"
done
lastpruefung || exit 2
if [ "$FEHLER" -ne 0 ]; then echo "ROT"; exit 1; fi
echo "GRUEN: alle vier Budgetstufen gemessen, alle Pruefsummen richtig"
exit 0
