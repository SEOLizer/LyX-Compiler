#!/usr/bin/env bash
# tests/pc_ziel_3740_test.sh -- #3740: Zielprofil, Schaetzung, target_cycles.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
baue() { local q="$1" o="$2"; shift 2; rm -f "$o"; timeout 120 "$LYXC" --std-path="$ROOT" "$q" -o "$o" "$@" > log 2>&1; }

printf 'id = t\nversion = 1\narch = x86_64\ncost.default = 1\ncost.mem = 4\ncost.mul = 3\ncost.div = 40\ncost.branch = 1\ncost.call = 2\ncost.simd = 1\n' > p.prof
prog() { # attribut  [rumpfzeile]
  printf '@performance(%s)\nfn calc(data: int64): int64 { var s: int64 := 0; %s return s; }\nfn main(): int64 { var p: int64 := mmap(0, 4096, 3, 34, 0 - 1, 0); return calc(p); }\n' "$1" "${2:-for i := 0 to 31 do { s := s ^ peek64(data + i * 8); \}}" > p.lyx
}
schaetz() { grep -o 'geschaetzt [0-9]*' log | head -1 | awk '{print $2}'; }

prog 'target_cycles: 100000, evidence: "estimate"'
baue p.lyx a --target-profile=p.prof --explain-performance && grep -q 'TARGET_MET' log && ok || no MET "$(grep -m2 -E 'LYX|error' log)"
n=$(schaetz); [ -n "$n" ] && [ "$n" -gt 200 ] && [ "$n" -lt 20000 ] && ok || no Zahl "$n"
baue p.lyx a --explain-performance && grep -q 'TARGET_UNKNOWN.*--target-profile' log && ok || no "ohne Profil" "$(grep LYX log)"
# doppelte Kosten verdoppeln die Schaetzung: das Profil wirkt
sed 's/= \([0-9]*\)$/= \10/' p.prof | sed 's/^version = 10/version = 1/' > p10.prof
baue p.lyx a --target-profile=p10.prof --explain-performance; m=$(schaetz); [ "$m" = "$((n * 10))" ] && ok || no "Kosten wirken" "$n $m"

prog 'target_cycles: 1, evidence: "estimate"'
baue p.lyx b --target-profile=p.prof && grep -q 'warning: LYX-PERF-007.*TARGET_MISSED' log && ok || no MISSED "$(grep -m2 -E 'LYX|error' log)"
printf 'block_missed = true\n' | cat p.prof - > pb.prof
baue p.lyx b --target-profile=pb.prof; [ $? != 0 ] && [ ! -f b ] && grep -q 'error.*LYX-PERF-007' log && ok || no block "$(head -3 log)"

# Schaetzung ist nie ein Nachweis: max_cycles bleibt unbewiesen
prog 'max_cycles: 500'
baue p.lyx c --target-profile=p.prof; [ $? != 0 ] && [ ! -f c ] && grep -q 'LYX-PERF-004.*UNPROVEN' log && ok || no max_cycles "$(grep -m2 error log)"
# --perf-profile (Name aus dem Issue) laedt dasselbe Profil
prog 'target_cycles: 500000, evidence: "estimate"'
baue p.lyx d1 --target-profile=p.prof --explain-performance; grep 'TARGET\|performance:' log > d1.txt
baue p.lyx d2 --perf-profile=p.prof --explain-performance; grep 'TARGET\|performance:' log > d2.txt
grep -q 'TARGET_MET' d2.txt && cmp -s d1.txt d2.txt && ok || no perf-profile "$(cat d2.txt)"

# unbeschraenkte Schleife: unbekannt, nie 0
prog 'target_cycles: 100000, evidence: "estimate"' 'var i: int64 := 0; while (i < data) { s := s + 1; i := i + 1; }'
baue p.lyx d --target-profile=p.prof && grep -q 'TARGET_UNKNOWN.*feste Durchlaufzahl' log && ok || no unbekannt "$(grep -m2 LYX log)"

# Freigabe: ein weiches Ziel sperrt nicht, ein Zustand wird aber berichtet
prog 'target_cycles: 1, evidence: "estimate", max_heap: 0'
baue p.lyx e --target-profile=p.prof --perf-report=r.json
V="$("$LYXC" --version | head -1 | awk '{print $2}')"
python3 -I "$ROOT/tools/evidence_check.py" r.json e --freigabe "$V" > chk 2>&1; grep -q '^OK' chk && ok || no Freigabe "$(cat chk)"
grep -q '"ESTIMATED"' r.json && ok || no "Nachweisart" "kein ESTIMATED"

printf 'foo = 1\n' | cat p.prof - > q.prof
prog 'target_cycles: 5, evidence: "estimate"'
baue p.lyx f --target-profile=q.prof; [ $? != 0 ] && grep -q 'unbekannter Schluessel foo' log && ok || no "Schluessel" "$(head -2 log)"
grep -v cost.mem p.prof > q.prof
baue p.lyx f --target-profile=q.prof; [ $? != 0 ] && grep -q 'Pflicht' log && ok || no "Pflicht" "$(head -2 log)"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
