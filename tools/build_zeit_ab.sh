#!/usr/bin/env bash
# tools/build_zeit_ab.sh -- Selbstbau-Zeit: alter gegen neuer Compiler, A/B-Paare (#3015, Abnahme 4).
#
# Jedes Paar: src/lyxc.lyx mit dem ALTEN und mit dem NEUEN Compiler uebersetzen, Reihenfolge
# wechselnd. SKAL_LAEUFE Paare (min. 11). Verdikt: ROT, wenn der Median NEU den Median ALT um
# mehr als das groessere Rauschen (mittlere 60 %) uebersteigt; sonst GRUEN ("nicht schlechter").
#
# Umgebung: ALT_LYXC (Standard: Kopie von $ROOT/lyxc vor dem Lauf),
#           NEU_LYXC (Standard: mit ALT_LYXC aus dem aktuellen Baum gebaut).
# Exit:  0 GRUEN (nicht langsamer ueber dem Rauschen)
#        1 ROT   (neuer Compiler langsamer ueber dem Rauschen)
#        2 NICHT MESSBAR (Last, Bau fehlgeschlagen, Laufzeit fehlt)
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
LAEUFE="${SKAL_LAEUFE:-11}"
if [ "$LAEUFE" -lt 11 ]; then echo "FEHLER: SKAL_LAEUFE=$LAEUFE, mindestens 11 verlangt" >&2; exit 2; fi
OUT="$ROOT/build/build_zeit_ab"
mkdir -p "$OUT"
. "$ROOT/tools/lib/rt_messung.sh"

ALT="${ALT_LYXC:-$OUT/lyxc_alt}"
[ -n "${ALT_LYXC:-}" ] || cp "$LYXC" "$ALT"
NEU="${NEU_LYXC:-$OUT/lyxc_neu}"
if [ -z "${NEU_LYXC:-}" ]; then
  if ! ( cd "$OUT" && "$ALT" --std-path="$ROOT" "$ROOT/src/lyxc.lyx" -o "$NEU" ) > "$OUT/bau_neu.log" 2>&1; then
    echo "NICHT MESSBAR: neuer Compiler baut nicht: $(grep -m1 -i error "$OUT/bau_neu.log")"; exit 2
  fi
fi
lastpruefung || exit 2

: > "$OUT/alt.ms"; : > "$OUT/neu.ms"
zeit() { # compiler, ausgabe -> Millisekunden
  local t0 t1; t0=$(date +%s%N)
  ( cd "$OUT" && "$1" --std-path="$ROOT" "$ROOT/src/lyxc.lyx" -o "$2" ) > /dev/null 2>&1 || return 1
  t1=$(date +%s%N); echo $(( (t1 - t0) / 1000000 ))
}
for r in $(seq 1 "$LAEUFE"); do
  if [ $(( r % 2 )) -eq 1 ]; then order="alt neu"; else order="neu alt"; fi
  for c in $order; do
    if [ "$c" = alt ]; then bin="$ALT"; dst="$OUT/x_alt"; else bin="$NEU"; dst="$OUT/x_neu"; fi
    ms="$(zeit "$bin" "$dst")" || { echo "NICHT MESSBAR: Bau mit $c fehlgeschlagen (Lauf $r)"; exit 2; }
    echo "$ms" >> "$OUT/$c.ms"
  done
done
lastpruefung || exit 2

MA="$(med < "$OUT/alt.ms")"; MN="$(med < "$OUT/neu.ms")"
RA="$(rausch < "$OUT/alt.ms")"; RN="$(rausch < "$OUT/neu.ms")"
RAU=$(awk -v a="$RA" -v b="$RN" 'BEGIN { print (a > b) ? a : b }')
DIFF=$(( MN - MA ))
echo "Selbstbau-Zeit, src/lyxc.lyx, Paare=$LAEUFE (Reihenfolge wechselnd)"
echo "median_alt_ms=$MA rauschen_alt_ms=$RA"
echo "median_neu_ms=$MN rauschen_neu_ms=$RN"
echo "differenz_ms=$DIFF rauschen_max_ms=$RAU"
if [ "$DIFF" -gt "$RAU" ]; then echo "ROT: neuer Compiler langsamer ueber dem Rauschen"; exit 1; fi
echo "GRUEN: nicht langsamer als der alte Compiler ueber dem Rauschen"
exit 0
