#!/usr/bin/env bash
# tests/pc_suche_3739_test.sh -- #3739/#3743: --perf-search.
# Gemessen wird das Erzeugnis: Byteidentitaet, Laufergebnis, Meldungen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
baue() { local q="$1" o="$2"; shift 2; rm -f "$o"; timeout 120 "$LYXC" --std-path="$ROOT" "$q" -o "$o" "$@" > log 2>&1; }

cat > s.lyx <<'EOF'
@performance(max_code_size: 500)
fn calculate(data: int64): int64 { var s: int64 := 0; for i := 0 to 31 do { s := s ^ peek64(data + i * 8); } return s; }
fn main(): int64 { var p: int64 := mmap(0, 4096, 3, 34, 0 - 1, 0); poke64(p + 8, 5); return calculate(p) - 5; }
EOF
baue s.lyx s0 && ok || no "ohne Suche" "$(grep -m2 error log)"
baue s.lyx soff --perf-search=off && cmp -s s0 soff && ok || no "off" "weicht ab"
baue s.lyx s1 --perf-search=bounded --explain-performance && ./s1 && ok || no "bounded" "$(grep -m3 error log)"
grep -q 'Gewaehlt: calculate=scalar' log && ok || no "Gewinner" "$(grep -E 'Plan|Gewaehlt' log)"
# #3743: kleine Gruppe (5 Plaene) wird ganz geprueft
grep -q 'search_complete: true' log && ! grep -q 'NOT_EXPLORED' log && ok || no "klein vollstaendig" "$(grep -E 'search|NOT_' log)"
cmp -s s0 s1 && no "Suche wirkt" "Image gleich" || ok
baue s.lyx s2 --perf-search=bounded --perf-search-reverse --explain-performance && cmp -s s1 s2 && ok || no "Reihenfolge" "anderes Image"
baue s.lyx s3 --perf-search=weg; [ $? != 0 ] && grep -q 'off|bounded' log && ok || no "Wert" "$(head -2 log)"

sed 's/max_code_size: 500/max_code_size: 100/' s.lyx > t.lyx
baue t.lyx t1 --perf-search=bounded; rc=$?
[ $rc != 0 ] && [ ! -f t1 ] && grep -q 'LYX-PERF-005.*search_complete: true' log && ok || no "005" "$(grep -m3 error log)"
grep -q 'Plan calculate=scalar: calculate LYX-PERF-002' log && ok || no "005 Plaene" "$(grep Plan log)"
baue t.lyx t2 --perf-search=off; [ $? != 0 ] && grep -q 'LYX-PERF-002' log && [ ! -f t2 ] && ok || no "off prueft" "$(grep -m2 error log)"

# gemeinsamer Helfer: lokal normal (322 B) sprengt den Rufer, die Gruppe nicht
cat > g.lyx <<'EOF'
@performance(prefer: ["code_size"])
fn helfer(data: int64): int64 { var s: int64 := 0; for i := 0 to 31 do { s := s ^ peek64(data + i * 8); } return s; }
@performance(max_code_size: 300)
fn rufer(data: int64): int64 { return helfer(data) + 1; }
fn main(): int64 { var p: int64 := mmap(0, 4096, 3, 34, 0 - 1, 0); poke64(p + 8, 5); return rufer(p) - 6; }
EOF
baue g.lyx g0; [ $? != 0 ] && ok || no "Gruppe ohne Suche" "uebersetzt"
baue g.lyx g1 --perf-search=bounded --explain-performance && ./g1 && ok || no "Gruppe" "$(grep -m3 error log)"
grep -q 'Gewaehlt: helfer=scalar' log && ok || no "Gruppe Gewinner" "$(grep -E 'Plan|Gewaehlt' log)"

# festes variant und Funktion ohne Schleife: nichts zu suchen
sed 's/max_code_size: 500/max_code_size: 500, variant: "unroll2"/' s.lyx > v.lyx
baue v.lyx v1 --perf-search=bounded --explain-performance && grep -q 'keine waehlbare Funktion' log && ok || no "variant fest" "$(grep -m3 -E 'error|Plan' log)"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
