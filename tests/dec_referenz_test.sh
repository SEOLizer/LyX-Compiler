#!/usr/bin/env bash
# tests/dec_referenz_test.sh — #3689: Referenzfaelle @decision(exact); eine
# verfaelschte Zeile muss rot werden.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
CSV="$ROOT/tests/data/num/degrees.csv"
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

if ! "$LYXC" "$ROOT/tests/dec_referenz.lyx" --std-path="$ROOT" -o "$TMP/ref" > "$TMP/bau.log" 2>&1; then
  cat "$TMP/bau.log"; echo "FAIL Uebersetzung"; exit 1
fi
if out="$("$TMP/ref" "$CSV")"; then ok "Referenzfaelle"; else no "Referenzfaelle" "$out"; fi

verfaelscht() { # <name> <awk-programm>
  awk -F, -v OFS=, "$2" "$CSV" > "$TMP/f.csv"
  if cmp -s "$CSV" "$TMP/f.csv"; then no "$1" "Verfaelschung hat nichts geaendert"; return; fi
  if "$TMP/ref" "$TMP/f.csv" > "$TMP/f.log"; then no "$1" "blieb gruen"; else ok "$1 wird rot"; fi
}
verfaelscht "Wert 24 Bit bei raw=203"  '$1==203{$4=$4+8}{print}'
verfaelscht "Toleranz 53 Bit"          '$1==7{$9=0}{print}'
verfaelscht "Festkommawert 21"         '$1==7{$16=$16+1}{print}'
verfaelscht "Zeile fehlt"              '$1!=7{print}'

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
