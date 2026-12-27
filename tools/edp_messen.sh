#!/usr/bin/env bash
# #3759 (EDP-09): Baseline fuer Buildaufwand und Anteil UNPROVEN je Ursache.
#   tools/edp_messen.sh [wiederholungen]
# Teil 1: Bauzeit der Demo ohne und mit --evidence-report, abwechselnd; der erste
#         Lauf heisst "erster", die uebrigen "warm" (Seitencache wird NICHT geleert).
# Teil 2: Korpus examples/*.lyx, die ohne Vertrag uebersetzen. In einer KOPIE
#         bekommt jede Funktion auf oberster Ebene @no_heap @no_network; gezaehlt
#         wird, was lyxc je Funktion urteilt.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
N="${1:-10}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cp "$ROOT/examples/edp/demo/v1_gueltig.lyx" "$TMP/app.lyx"
cd "$TMP" || exit 1
ms() { local a b; a=$(date +%s%N); timeout 300 "$@" >/dev/null 2>&1 || echo "Bau gescheitert: $*" >&2; b=$(date +%s%N); echo $(( (b - a) / 1000000 )); }
med() { sort -n | awk '{a[NR]=$1} END {print a[int((NR+1)/2)]}'; }
: > ohne; : > mit
for i in $(seq 0 "$N"); do
  ms "$LYXC" "--std-path=$ROOT" app.lyx -o app >> ohne
  ms "$LYXC" "--std-path=$ROOT" app.lyx -o app --evidence-report r.json >> mit
done
echo "Bauzeit in ms (Demo, n=$N warm)"
echo "  ohne Bericht: erster $(head -1 ohne), warm Median $(tail -n +2 ohne | med)"
echo "  mit  Bericht: erster $(head -1 mit), warm Median $(tail -n +2 mit | med)"

korpus=0; fns=0; aus=0; : > ursachen
for f in "$ROOT"/examples/*.lyx; do
  cp "$f" k.lyx
  timeout 60 "$LYXC" "--std-path=$ROOT" k.lyx -o k >/dev/null 2>&1 || { aus=$((aus+1)); continue; }
  n=$(grep -cE '^(pub )?fn ' k.lyx)
  [ "$n" -gt 0 ] || continue
  sed -i -E 's/^((pub )?fn )/@no_heap @no_network\n\1/' k.lyx
  timeout 120 "$LYXC" "--std-path=$ROOT" k.lyx -o k > log 2>&1; rc=$?
  # Ohne Vertragsmeldung gescheitert: nicht als PASS zaehlen.
  if [ $rc != 0 ] && ! grep -q 'LYX-PERF-00[23]' log; then aus=$((aus+1)); continue; fi
  korpus=$((korpus+1)); fns=$((fns+n))
  grep -E 'LYX-PERF-00[23]' log >> ursachen
done
echo "Korpus: $korpus Programme aus examples/, $fns Funktionen, $((fns*2)) Verpflichtungen; ausgelassen $aus"
echo "  FAIL (LYX-PERF-002):     $(grep -c LYX-PERF-002 ursachen)"
echo "  UNPROVEN (LYX-PERF-003): $(grep -c LYX-PERF-003 ursachen)"
echo "UNPROVEN je Ursache:"
grep LYX-PERF-003 ursachen | sed -E "s/.*(erste offene Kante|nicht beweisbar): //; s/'[^']*'//g; s/ (ueber|an|in) [A-Za-z_0-9.]+.*//; s/, Pfad .*//; s/ *\(.*//" | sort | uniq -c | sort -rn
