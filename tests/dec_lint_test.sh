#!/usr/bin/env bash
# tests/dec_lint_test.sh — #3698: W041 nur mit belegtem abweichendem Fall
# (unmarkierter num-Vergleich), sonst still; nichts wird umgestellt.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
AD='mode: adaptive, bits: 24, max_bits: 53'
P53='mode: precision, bits: 53'

# prog <numeric> <bedingung> [praefix] [argumenttyp]
prog() {
  cat > "$TMP/p.lyx" <<LYX
import std.io;
type Raw = int64 range -1000..1000;
type Klein = int64 range 0..100;
@accuracy(abs: 0.000001, rel: 0.0)
@numeric($1)
fn degrees(raw: Raw): f64 { var x: num := raw as num; return (x / 10) as f64; }
fn p(raw: ${4:-Raw}): int64 { ${3:-} if ($2) { return 1; } return 0; }
fn main(): int64 { PrintInt(p(100)); return 0; }
LYX
}
lint() { "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" --lint "$@" > "$TMP/l.log" 2>&1; }

# meldet <name> <soll-eingabe|-> <schalter> <prog-argumente...>
fall() {
  local name="$1" soll="$2" sw="$3"; shift 3
  prog "$@"
  if ! lint $sw; then no "$name" "$(grep -m3 -E 'error|DEC|NUM' "$TMP/l.log")"; return; fi
  if [ "$soll" = - ]; then
    if grep -q W041 "$TMP/l.log"; then no "$name" "$(grep W041 "$TMP/l.log")"; else ok "$name: still"; fi
  elif grep -qE "p\.lyx:7: W041 .*input $soll \(.*'degrees'" "$TMP/l.log"; then ok "$name: raw = $soll"
  else no "$name" "$(grep -E 'W0' "$TMP/l.log")"; fi
}
fall "adaptiv >= 20.3"                   203 -W041 "$AD"  'degrees(raw) >= 20.3'
fall "adaptiv >= 20.3, --warn-all"       203 --warn-all "$AD" 'degrees(raw) >= 20.3'
fall "p53 >= 20.3 (stimmt)"              -   -W041 "$P53" 'degrees(raw) >= 20.3'
fall "p53 >= 20.300000000000001"         203 -W041 "$P53" 'degrees(raw) >= 20.300000000000001'
fall "Argumenttyp schliesst 203 aus"     -   -W041 "$AD"  'degrees(raw) >= 20.3' '' Klein
fall "markiert"                          -   -W041 "$AD"  'degrees(raw) >= 20.3' '@decision(exact)'
fall "negative Schwelle ohne Abweichung" -   -W041 "$P53" 'degrees(raw) >= -20.0'
fall "ohne -W041 (Gruppe Stil)"          -   ""    "$AD"  'degrees(raw) >= 20.3'
fall "@allow(W041)"                      -   -W041 "$AD"  'degrees(raw) >= 20.3' '@allow(W041)'

# Der Hinweis aendert nichts am Erzeugnis.
prog "$AD" 'degrees(raw) >= 20.3'
lint -W041 && mv "$TMP/p" "$TMP/mit" && lint && if cmp -s "$TMP/p" "$TMP/mit"; then ok "Erzeugnis unveraendert"; else no "Erzeugnis"; fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
