#!/usr/bin/env bash
# tools/alloc_huge_ab.sh -- Zeitgewinn der Riesenseiten oberhalb der Schwelle (#3015, Abnahme 3).
#
# A/B-Paare: je Lauf einmal MIT und einmal OHNE Riesenseiten-Hinweis, Reihenfolge wechselnd,
# Block 4 MiB (oberhalb APOOL_HUGE_MIN = 2 MiB), 1 000 000 Allokationen zu 64 Byte.
# Verdikt: GRUEN, wenn der Median MIT den Median OHNE um mehr als das groessere Rauschen
# (Spannweite der mittleren 60 %) unterbietet. Sonst ROT (kein belegter Gewinn), nicht
# "nicht messbar".
#
# Exit:  0 GRUEN         Gewinn ueber dem Rauschen belegt
#        1 ROT           kein Gewinn ueber dem Rauschen, oder MIT langsamer
#        2 NICHT MESSBAR fremde Last zu hoch, Probe nicht uebersetzbar, Lauf fehlgeschlagen
#        3 UEBERSPRUNGEN THP ist "never" (Host kann keine Riesenseiten): kein Urteil
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
LAEUFE="${SKAL_LAEUFE:-11}"
if [ "$LAEUFE" -lt 11 ]; then echo "FEHLER: SKAL_LAEUFE=$LAEUFE, mindestens 11 verlangt" >&2; exit 2; fi
N="${ALLOC_N:-1000000}"
B=8589934592   # Budget -> 8 Arbeiter, Block 4 MiB
OUT="$ROOT/build/alloc_huge_ab"
mkdir -p "$OUT"
. "$ROOT/tools/lib/rt_messung.sh"

THP="$(cat /sys/kernel/mm/transparent_hugepage/enabled 2>/dev/null)"
if [ -z "$THP" ] || printf '%s' "$THP" | grep -q '\[never\]'; then
  echo "UEBERSPRUNGEN: THP ist '${THP:-nicht lesbar}'; Riesenseiten nicht verfuegbar, kein Urteil."; exit 3
fi
if ! "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_alloc_durchsatz_3015_probe.lyx" -o "$OUT/probe" > "$OUT/build.log" 2>&1; then
  echo "NICHT MESSBAR: Probe uebersetzt nicht: $(grep -m1 -i error "$OUT/build.log")"; exit 2
fi
lastpruefung || exit 2

: > "$OUT/mit"; : > "$OUT/ohne"
for r in $(seq 1 "$LAEUFE"); do
  if [ $(( r % 2 )) -eq 1 ]; then order="1 0"; else order="0 1"; fi
  for h in $order; do
    AUS="$("$OUT/probe" "$B" 8 "$N" "$h")"
    ns="$(printf '%s\n' "$AUS" | ZAHL ns)"
    if [ -z "$ns" ]; then echo "NICHT MESSBAR: Lauf $r (huge $h) ohne Zeitangabe"; exit 2; fi
    if [ "$h" = 1 ]; then echo "$ns" >> "$OUT/mit"; else echo "$ns" >> "$OUT/ohne"; fi
  done
done
lastpruefung || exit 2

M1="$(med < "$OUT/mit")"; M0="$(med < "$OUT/ohne")"
R1="$(rausch < "$OUT/mit")"; R0="$(rausch < "$OUT/ohne")"
RAU=$(awk -v a="$R1" -v b="$R0" 'BEGIN { print (a > b) ? a : b }')
DIFF=$(( M0 - M1 ))
echo "Riesenseiten A/B, Block 4 MiB, N=$N, Laeufe=$LAEUFE je Seite (Reihenfolge wechselnd)"
echo "median_mit_ns=$M1 rauschen_mit_ns=$R1"
echo "median_ohne_ns=$M0 rauschen_ohne_ns=$R0"
echo "gewinn_ns=$DIFF rauschen_max_ns=$RAU"
if [ "$DIFF" -gt "$RAU" ]; then echo "GRUEN: Gewinn $DIFF ns je Lauf ueber dem Rauschen $RAU ns"; exit 0; fi
if [ $(( -DIFF )) -gt "$RAU" ]; then echo "ROT: MIT ist langsamer als OHNE ueber dem Rauschen"; exit 1; fi
echo "ROT: kein belegter Gewinn (Differenz $DIFF ns liegt im Rauschen $RAU ns)"
exit 1
