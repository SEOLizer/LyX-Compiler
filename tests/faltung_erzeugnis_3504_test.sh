#!/usr/bin/env bash
# tests/faltung_erzeugnis_3504_test.sh — #3504: schaltet eine Mutante die Faltung
# in cg_foldConst ab, bleibt die Ausgabe gleich; nur das Erzeugnis aendert sich.
# Gemessen wird darum: ein konstanter Ausdruck ergibt dasselbe x86-Erzeugnis wie
# sein Wert als Literal.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
T="${TMPDIR:-/tmp}/fe3504.$$"; mkdir -p "$T"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
bau() { printf 'fn main(): int64 { var x: int64 := %s; PrintInt(x); return 0; }\n' "$1" > "$T/p.lyx"; rm -f "$T/$2"
  ( cd "$T" && ulimit -v 8000000 && "$LYXC" --std-path="$ROOT" p.lyx -o "$2" ) >"$T/log" 2>&1; }
for f in "6 + 7=13" "6 * 7=42" "-(7)=-7" "100 - 7=93" "6 * 7 + 1=43"; do
  if bau "${f%=*}" a && bau "${f#*=}" b && cmp -s "$T/a" "$T/b"; then PASS=$((PASS+1))
  else echo "FAIL ${f%=*}: nicht gefaltet"; FAIL=$((FAIL+1)); fi
done
# Gegenprobe: ein anderer Wert ergibt ein anderes Erzeugnis.
if bau "6 + 7" a && bau "14" b && ! cmp -s "$T/a" "$T/b"; then PASS=$((PASS+1)); else echo "FAIL gegenprobe"; FAIL=$((FAIL+1)); fi
# Eine Modulvariable ist keine Konstante: `G + 1` wird zur Laufzeit gerechnet.
printf 'var G: int64 := 5;\nfn main(): int64 { PrintInt(G + 1); return 0; }\n' > "$T/p.lyx"; rm -f "$T/a"
( cd "$T" && ulimit -v 8000000 && "$LYXC" --std-path="$ROOT" p.lyx -o a ) >"$T/log" 2>&1
if [ "$(cd "$T" && timeout 20 ./a)" = 6 ]; then PASS=$((PASS+1)); else echo "FAIL modulvariable"; FAIL=$((FAIL+1)); fi
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
