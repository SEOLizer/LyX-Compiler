#!/usr/bin/env bash
# tests/num_degrees_ref_test.sh — #3647: Referenzdaten degrees mit std/rat
# nachrechnen; eine verfälschte Zeile muss rot werden.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
CSV="$ROOT/tests/data/num/degrees.csv"
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

if ! "$LYXC" "$ROOT/tests/num_degrees_ref.lyx" --std-path="$ROOT" -o "$TMP/ref" > "$TMP/bau.log" 2>&1; then
  cat "$TMP/bau.log"; echo "FAIL Uebersetzung"; exit 1
fi
if out="$("$TMP/ref" "$CSV")"; then ok "Referenz stimmt"; else no "Referenz" "$out"; fi

# Verfälschungen: je genau eine Zeile bzw. ein Feld.
verfaelscht() { # <name> <awk-programm>
  awk -F, -v OFS=, "$2" "$CSV" > "$TMP/f.csv"
  if cmp -s "$CSV" "$TMP/f.csv"; then no "$1" "Verfälschung hat nichts geändert"; return; fi
  if "$TMP/ref" "$TMP/f.csv" > "$TMP/f.log"; then no "$1" "blieb grün"; else ok "$1 wird rot"; fi
}
verfaelscht "Mantisse 24"      'NR==5{$4=$4+1}{print}'
verfaelscht "Entscheidung 53"  'NR==5{$9=1-$9}{print}'
verfaelscht "Festkommawert 19" 'NR==900{$14=$14+1}{print}'
verfaelscht "Sollbruch"        'NR==3{$2=$2+1}{print}'
verfaelscht "Zeile fehlt"      'NR!=700{print}'

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
