#!/usr/bin/env bash
# #3746: Kennzahlen (Konzept 13.2) an den Demoprogrammen.
#   tools/perf_kennzahlen.sh <lyxc> [kern] [laeufe]
set -uo pipefail
export LC_ALL=C
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
lyxc="$1"; kern="${2:-0}"; n="${3:-7}"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
q="$ROOT/examples/performance/xor_groesse.lyx"
sed '/^@performance/d' "$q" > "$tmp/ohne.lyx"
# Mittlere Buildzeit in ms; "vor" laeuft vor jedem Bau.
zeit() { # vor, quelle, schalter...
  local vor="$1" src="$2" s=0 a e i; shift 2
  for ((i = 0; i < n; i++)); do
    eval "$vor"; a=$(date +%s%N)
    "$lyxc" --std-path="$ROOT" "$src" -o "$tmp/bin" "$@" > "$tmp/log" 2>&1
    e=$(date +%s%N); s=$((s + (e - a) / 1000000))
  done
  echo $((s / n))
}
echo "Last: $(cut -d' ' -f1-3 /proc/loadavg), Laeufe: $n"
echo "Buildzeit ohne Attribut: $(zeit : "$tmp/ohne.lyx") ms"
echo "Buildzeit mit Pruefung ohne Suche (Grenze 4096): $(sed 's/max_code_size: [0-9]*/max_code_size: 4096/' "$q" > "$tmp/weit.lyx"; zeit : "$tmp/weit.lyx") ms"
echo "Buildzeit mit Suche, Cache leer: $(zeit "rm -f $tmp/c" "$q" --perf-search=bounded --perf-cache="$tmp/c") ms"
echo "Buildzeit mit Suche, Cache warm: $(zeit : "$q" --perf-search=bounded --perf-cache="$tmp/c") ms"
"$lyxc" --std-path="$ROOT" "$q" -o "$tmp/bin" --perf-search=bounded --explain-performance --perf-report "$tmp/r.json" > "$tmp/log" 2>&1
echo "Erzeugte Kandidaten: $(grep -c '^Plan ' "$tmp/log")"
echo "Imagegroesse: $(stat -c %s "$tmp/bin") Byte"
python3 -I - "$tmp/r.json" <<'PY'
import json, sys
def alle(x):
    if isinstance(x, dict):
        if "status" in x and "enforcement" in x: yield x
        for v in x.values(): yield from alle(v)
    elif isinstance(x, list):
        for v in x: yield from alle(v)
o = list(alle(json.load(open(sys.argv[1]))))
offen = [v for v in o if v["status"] != "PASS"]
print(f"Verpflichtungen ohne PASS: {len(offen)} von {len(o)}")
PY
# Gewinnerwechsel und Abweichung: fuenf unabhaengige Messrunden.
m="$ROOT/examples/performance/xor_mess.lyx"
: > "$tmp/gew"
for r in 1 2 3 4 5; do
  rm -rf "$tmp/k" "$tmp/auf"; mkdir "$tmp/k"
  "$lyxc" --std-path="$ROOT" "$m" -o "$tmp/x" --perf-search=bounded --perf-kandidaten="$tmp/k" --perf-auftrag="$tmp/auf" > "$tmp/log" 2>&1
  bash "$ROOT/tools/perf_messen.sh" "$tmp/auf" "$tmp/erg$r" "$tmp/k" "$kern"
  "$lyxc" --std-path="$ROOT" "$m" -o "$tmp/x" --perf-search=bounded --perf-messung="$tmp/erg$r" --perf-auftrag="$tmp/sieger" --explain-performance > "$tmp/log" 2>&1
  w="$(sed -n 's/^Gewaehlt: calculate=//p' "$tmp/log" | head -1)"
  sh="$(tail -1 "$tmp/sieger" | sed 's/code=\([0-9a-f]*\).*/\1/')"
  echo "Messrunde $r: Gewinner $w"
  echo "$w" >> "$tmp/gew"
  echo "$sh" > "$tmp/sh$r"
done
# Wiederholungsmessung (gleiche Eingabeklassen, kein zurueckgehaltener
# Korpus): der Gewinner aus Runde r gegen die
# Messung der Runde r+1 (groesstes p99 je Kandidat, gewaehlt / kleinstes).
for r in 1 2 3 4; do
  v="$(awk -v s="code=$(cat "$tmp/sh$r")" '/^code=/ { p=""; for (i=1;i<=NF;i++) if ($i ~ /^p99=/) p=substr($i,5)+0; if (p>g[$1]) g[$1]=p }
    END { for (k in g) if (min=="" || g[k]<min) min=g[k]; if (s in g) printf "%.3f", g[s]/min; else print "unbekannt" }' "$tmp/erg$((r + 1))")"
  echo "Gewinner aus Runde $r in Runde $((r + 1)): p99 gewaehlt/schnellstes $v"
done
echo "Gewinnerwechsel: $(awk 'NR>1 && $0!=p {c++} {p=$0} END{print c+0}' "$tmp/gew") in $(($(wc -l < "$tmp/gew") - 1)) Uebergaengen"
