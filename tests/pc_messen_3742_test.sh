#!/usr/bin/env bash
# tests/pc_messen_3742_test.sh -- #3742: Auswertung (Rang ceil(0,99 n)),
# Messbindung an den Code-Hash, TARGET_UNKNOWN, LYX-PERF-008. Die Werte hier
# sind synthetisch; ein echter Lauf ist examples/performance/xor_mess.lyx.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
MESS="$ROOT/tools/perf_messen.sh"
baue() { local q="$1" o="$2"; shift 2; rm -f "$o"; timeout 120 "$LYXC" --std-path="$ROOT" "$q" -o "$o" "$@" > log 2>&1; }

# Werte 1..2000 in zufaelliger Folge: Rang ceil(0,99*2000)=1980
{ echo "Z core_cycles"; echo "R 5"; seq 1 2000 | sort -R | sed 's/^/S k /'; } > roh
bash "$MESS" --auswerten roh h f > erg
grep -q ' n=2000 p99=1980 median=1000 max=2000 ' erg && grep -q 'zuverlaessig=ja' erg && ok || no Rang "$(cat erg)"
{ echo "Z core_cycles"; echo "R 5"; seq 1 1001 | sed 's/^/S k /'; } > roh
bash "$MESS" --auswerten roh h f | grep -q ' p99=991 ' && ok || no "Rang 1001" "ceil(990,99)=991"
{ echo "Z core_cycles"; echo "R 100"; for i in $(seq 1000); do echo "S k 150"; done; } > roh
bash "$MESS" --auswerten roh h f | grep -q 'zuverlaessig=nein' && ok || no Rahmen "zu gross nicht gemeldet"
echo "Z fehlt" > roh
bash "$MESS" --auswerten roh h f | grep -q 'zaehler=fehlt' && ok || no Zaehler "fehlt nicht gemeldet"

printf '@performance(target_cycles: 100, evidence: "measured", max_stack: 4096)\nfn calc(n: int64): int64 { return n + 1; }\nfn main(): int64 { return calc(0) - 1; }\n' > p.lyx
baue p.lyx a --perf-auftrag=auf && grep -q 'TARGET_UNKNOWN.*keine --perf-messung' log && ok || no "ohne Messung" "$(grep LYX log)"
H="$(head -1 auf | sed 's/code=\([0-9a-f]*\).*/\1/')"
[ ${#H} = 64 ] && grep -q 'symbol=calc ziel=100' auf && ok || no Auftrag "$(cat auf)"
zeile() { echo "code=$1 symbol=calc zaehler=$2 klasse=k n=30000 p99=$3 zuverlaessig=ja"; }
{ zeile "$H" core_cycles 80; zeile "$H" core_cycles 90; } > m
baue p.lyx a --perf-messung=m --explain-performance && grep -q 'TARGET_MET.*p99 90' log && ok || no MET "$(grep LYX log)"
zeile "$H" core_cycles 190 > m
baue p.lyx a --perf-messung=m && grep -q 'TARGET_MISSED.*p99 190' log && ok || no MISSED "$(grep LYX log)"
zeile "$H" ref_cycles 10 > m
baue p.lyx a --perf-messung=m && grep -q 'TARGET_UNKNOWN.*Kerntakte' log && ok || no rdtsc "$(grep LYX log)"
zeile 0000 core_cycles 10 > m
baue p.lyx a --perf-messung=m && grep -q 'TARGET_UNKNOWN.*keine Messung' log && ok || no "fremder Code" "$(grep LYX log)"
# Messung ueber der statischen Stapelschranke sperrt den Nachweis
echo "code=$H symbol=calc stack=100000" > m
baue p.lyx b --perf-messung=m; [ $? != 0 ] && [ ! -f b ] && grep -q 'LYX-PERF-008' log && ok || no 008 "$(grep LYX log)"
# Messung erfuellt nie max_cycles
sed 's/target_cycles: 100, evidence: "measured", /max_cycles: 500, /' p.lyx > q.lyx
baue q.lyx c --perf-messung=m; [ $? != 0 ] && grep -q 'LYX-PERF-004' log && ok || no max_cycles "$(grep error log)"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
