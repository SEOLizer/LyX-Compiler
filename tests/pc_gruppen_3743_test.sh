#!/usr/bin/env bash
# tests/pc_gruppen_3743_test.sh -- #3743: Suchgruppen und transitive Budgets.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
baue() { local q="$1" o="$2"; shift 2; rm -f "$o"; timeout 120 "$LYXC" --std-path="$ROOT" "$q" -o "$o" --perf-search=bounded --explain-performance "$@" > log 2>&1; }
RUMPF='var s: int64 := 0; for i := 0 to 31 do { s := s ^ peek64(data + i * 8); } return s;'
MAIN='fn main(): int64 { var p: int64 := mmap(0, 4096, 3, 34, 0 - 1, 0); poke64(p + 8, 5); return rufer(p) - 6; }'
wahl() { grep -m1 "Gewaehlt:" log; }

# prefer ["stack"] bei beiden: Gleichstand, also normal (groesste Fassung).
prog() { printf '@performance(prefer: ["stack"])\nfn helfer(data: int64): int64 { %s }\n%s\nfn rufer(data: int64): int64 { return helfer(data) + 1; }\n%s\n' "$RUMPF" "$1" "$MAIN" > g.lyx; }
prog '@performance(max_code_size: 100000, prefer: ["stack"])'
baue g.lyx weit && ./weit && wahl | grep -q 'helfer=normal' && ok || no "weites Budget" "$(wahl)"
# knappes Budget des Rufers: nur die kleinere Fassung des Helfers passt
prog '@performance(max_code_size: 300, prefer: ["stack"])'
baue g.lyx knapp && ./knapp && wahl | grep -q 'helfer=scalar' && ok || no "knappes Budget" "$(wahl) $(grep -m2 error log)"
GR="$(sed -n 's/.*Plan helfer=scalar.*; rufer code=\([0-9]*\).*/\1/p' log | head -1)"
[ -n "$GR" ] && [ "$GR" -le 300 ] && ok || no "Gesamtgroesse" "rufer=$GR"

# gemeinsamer Helfer ueber zwei Wege: zaehlt einmal
mal() { printf 'fn h(data: int64): int64 { %s }\nfn a(data: int64): int64 { return h(data); }\nfn b(data: int64): int64 { return %s; }\n@performance(max_code_size: 100000)\nfn rufer(data: int64): int64 { return a(data) + b(data) + 1; }\n%s\n' "$RUMPF" "$1" "$MAIN" > m.lyx; }
groesse() { rm -f r.json m; timeout 120 "$LYXC" --std-path="$ROOT" m.lyx -o m --explain-performance > log 2>&1; sed -n 's/.*rufer max_code_size Wert \([0-9]*\) B.*/\1/p' log | head -1; }
mal 'h(data)'; zwei="$(groesse)"; mal 'data'; ein="$(groesse)"
[ -n "$zwei" ] && [ -n "$ein" ] && [ $((zwei - ein)) -ge 0 ] && [ $((zwei - ein)) -lt 100 ] && ok || no "Helfer einmal" "zwei=$zwei eins=$ein"

# grosse Gruppe (125 Kombinationen): Suche begrenzt und als unvollstaendig gemeldet
{ for f in f1 f2 f3; do printf '@performance(prefer: ["code_size"])\nfn %s(data: int64): int64 { %s }\n' "$f" "$RUMPF"; done
  printf '@performance(max_code_size: 100000)\nfn rufer(data: int64): int64 { return f1(data) + f2(data) + f3(data); }\n'
  echo 'fn main(): int64 { var p: int64 := mmap(0, 4096, 3, 34, 0 - 1, 0); return rufer(p); }'; } > n.lyx
baue n.lyx n && ./n && grep -q 'NOT_EXPLORED: 121 Plaene' log && grep -q 'search_complete: false' log && ok || no "gross" "$(grep -E 'NOT_|search|error' log)"
cp n n.a; baue n.lyx n --perf-search-reverse && cmp -s n n.a && ok || no "Reihenfolge" "anderes Image"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
