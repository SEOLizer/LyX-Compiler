#!/usr/bin/env bash
# tests/pc_abnahme_3746_test.sh -- #3746: Zeilen der Abnahmematrix 13.1, die
# keine eigene Suite haben. Zuordnung aller Zeilen: docs/pc-abnahme.md.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
lauf() { printf '%s\n' "$1" > c.lyx; rm -f c; shift; timeout 120 "$LYXC" --std-path="$ROOT" c.lyx -o c "$@" > log 2>&1; }
printf 'id = a\nversion = 1\narch = x86_64\ncost.default = 1\ncost.mem = 4\ncost.mul = 3\ncost.div = 30\ncost.branch = 2\ncost.call = 5\ncost.simd = 1\nblock_missed = false\n' > prof
M='fn main(): int64 { return 0; }'

# Zeile 4: 32 Iterationen und unbekannter FFI -> keine Zeitzusage
lauf "@cap(system.exit) extern fn getpid(): int32 link \"libc.so.6\";
@performance(target_cycles: 100000, evidence: \"estimate\") fn f(): int64 { var s: int64 := 0; for i := 0 to 31 do { s := s + getpid() as int64; } return s; }
$M" --target-profile=prof
grep -q 'TARGET_UNKNOWN' log && ! grep -q 'TARGET_MET' log && ok || no "FFI" "$(grep -E 'LYX|TARGET|error' log | head -3)"

# Gegenprobe: ohne den FFI-Aufruf schaetzt dasselbe Profil
lauf "@performance(target_cycles: 100000, evidence: \"estimate\") fn f(): int64 { var s: int64 := 0; for i := 0 to 31 do { s := s + i; } return s; }
$M" --target-profile=prof --explain-performance
grep -q 'TARGET_MET' log && ok || no "Gegenprobe FFI" "$(grep -E 'LYX|TARGET|error' log | head -3)"

# Zeile 12: Erstinitialisierung legt einmal an -> Nullvertrag bleibt gesperrt
lauf "var gTab: int64 := 0;
@performance(max_heap: 0) fn f(i: int64): int64 { if (gTab == 0) { gTab := mmap(0, 4096, 3, 34, 0 - 1, 0); } return peek64(gTab + i * 8); }
$M"
[ $? != 0 ] && [ ! -e c ] && grep -q 'LYX-PERF-002' log && ok || no "Erstinitialisierung" "$(grep -m2 error log)"

# Zeile 12 bei Grenze > 0: die Schranke gilt fuer JEDEN Aufruf, auch den ersten
# (Erstinitialisierung) und den langsamen Zweig.
E="var gTab: int64 := 0;
fn auf(i: int64): int64 { if (gTab == 0) { gTab := mmap(0, 4096, 3, 34, 0 - 1, 0); } return peek64(gTab + i * 8); }"
lauf "$E
@performance(max_heap: 100) fn f(i: int64): int64 { return auf(i); }
$M"
[ $? != 0 ] && [ ! -e c ] && grep -q 'LYX-PERF-002.*max_heap' log && ok || no "Erstinit Grenze 100" "$(grep -m2 error log)"
lauf "$E
@performance(max_heap: 4096) fn f(i: int64): int64 { return auf(i); }
$M"
[ $? = 0 ] && ok || no "Erstinit Grenze 4096" "$(grep -m2 error log)"
S="fn langsam(x: int64): int64 { var a: int64[100]; a[x] := x; return a[x]; }"
lauf "$S
@performance(max_stack: 400) fn f(x: int64): int64 { if (x == 77) { return langsam(x); } return x; }
$M"
[ $? != 0 ] && [ ! -e c ] && grep -q 'LYX-PERF-002.*max_stack.*langsam' log && ok || no "langsamer Zweig" "$(grep -m2 error log)"

# Zeile 16: Suchlimit erreicht, kein Treffer -> keine Unmoeglichkeitsaussage
R='var s: int64 := 0; for i := 0 to 31 do { s := s ^ peek64(data + i * 8); } return s;'
lauf "@performance(prefer: [\"code_size\"]) fn f1(data: int64): int64 { $R }
@performance(prefer: [\"code_size\"]) fn f2(data: int64): int64 { $R }
@performance(prefer: [\"code_size\"]) fn f3(data: int64): int64 { $R }
@performance(max_code_size: 40) fn r(data: int64): int64 { return f1(data) + f2(data) + f3(data); }
$M" --perf-search=bounded
[ $? != 0 ] && [ ! -e c ] && grep -q 'LYX-PERF-005.*search_complete: false (keine Aussage ueber Unmoeglichkeit)' log && ok || no "Suchlimit" "$(grep -m2 error log)"

# Zeile 3: Schaetzung und Messung erfuellen nie eine harte Zyklengrenze
lauf "@performance(max_cycles: 500) fn f(): int64 { return 0; }
$M" --target-profile=prof --perf-report r.json
[ $? != 0 ] && [ ! -e c ] && grep -q 'LYX-PERF-004' log && ! grep -q '"status": *"PASS"' r.json 2>/dev/null && ok || no "harte Zyklen" "$(grep -m2 error log)"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
