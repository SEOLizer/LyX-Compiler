#!/usr/bin/env bash
# #3740/#3742: Kalibrierung des Kostenmodells. Vier Funktionen mit je 32
# Durchlaeufen: zwei zum Anpassen eines Faktors, zwei zur Kontrolle. Misst
# warme Einzelaufrufe (examples/performance/xor_mess.lyx) und druckt je
# Funktion Modell, gemessenen Median ohne Messrahmen und die Abweichung.
#   tools/perf_kalibrieren.sh <lyxc> <profil> [kern]
set -euo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
lyxc="$1"; profil="$(realpath "$2")"; kern="${3:-0}"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
i=0; faktor=""; : > "$tmp/tab"
while IFS='|' read -r rolle name rumpf; do
  sed -e "s|^  for i := 0 to 31 do { s := s ^ peek64(data + i \* 8); }\$|  $rumpf|" \
      -e 's|evidence: "measured"|evidence: "estimate"|' "$ROOT/examples/performance/xor_mess.lyx" > "$tmp/k.lyx"
  "$lyxc" --std-path="$ROOT" "$tmp/k.lyx" -o "$tmp/k" --target-profile="$profil" --explain-performance > "$tmp/log" 2>&1
  modell="$(sed -n 's/.*TARGET_[A-Z]* [0-9]* Zyklen (geschaetzt \([0-9]*\)).*/\1/p' "$tmp/log" | head -1)"
  taskset -c "$kern" "$tmp/k" messen > "$tmp/roh"
  [ "$(awk '$1=="Z"{print $2; exit}' "$tmp/roh")" = core_cycles ] || { echo "kein Kerntaktzaehler"; exit 1; }
  rahmen="$(awk '$1=="R"{print $2}' "$tmp/roh" | sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}')"
  med="$(awk '$1=="S"{print $3}' "$tmp/roh" | sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}')"
  echo "$rolle $name $modell $((med - rahmen))" >> "$tmp/tab"
done <<'FUNKTIONEN'
anpassen|xor|for i := 0 to 31 do { s := s ^ peek64(data + i * 8); }
anpassen|summe_mul|for i := 0 to 31 do { s := s + peek64(data + i * 8) * 3; }
kontrolle|und_oder|for i := 0 to 31 do { s := (s \| peek64(data + i * 8)) \& 1048575; }
kontrolle|zweimal|for i := 0 to 31 do { s := s + peek64(data + i * 8) + peek64(data + (31 - i) * 8); }
FUNKTIONEN
awk '$1=="anpassen"{f+=$4/$3; n++} {z[NR]=$0} END{
  k=f/n; printf "Faktor (gemessen/Modell) aus den Anpassfunktionen: %.3f\n", k
  for (i=1;i<=NR;i++) { split(z[i], a, " "); p=a[3]*k
    printf "%-9s %-10s Modell %5d  gemessen %5d  kalibriert %5.0f  Abweichung %+.0f %%\n", a[1], a[2], a[3], a[4], p, (p-a[4])*100/a[4] } }' "$tmp/tab"
