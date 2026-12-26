#!/usr/bin/env bash
# tests/dec_regression_test.sh — #3695: Regression am echten Compiler
# (precision 53): 0 abweichende Entscheidungen. Raster 2001 Stellen x 2001
# Rohwerte, dazu Grenzfaelle/Umformungen gegen std.rat und eine veraltete Formel.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

# lauf <name> <art> <erwartete Entscheidungen> [schalter]
lauf() {
  python3 -I "$ROOT/tests/lib/dec_erzeuge.py" "$2" "$TMP/$2.lyx" || { no "$1" "Erzeuger"; return; }
  local t0=$SECONDS
  if ! "$LYXC" "$TMP/$2.lyx" --std-path="$ROOT" -o "$TMP/$2" ${4:-} > "$TMP/bau.log" 2>&1; then
    no "$1" "$(grep -E 'error|DEC' "$TMP/bau.log" | head -3)"; return; fi
  local t1=$SECONDS
  local out; out="$("$TMP/$2" 2>&1)"
  echo "  $2 ${4:-}: Uebersetzung $((t1 - t0)) s, Lauf $((SECONDS - t1)) s"
  if [ "$out" = "$3 0" ]; then ok "$1: $3 Entscheidungen, 0 abweichend"; else no "$1" "$(head -5 <<<"$out")"; fi
}
lauf "Vollraster"                  raster 4004001
lauf "Grenzfaelle und Umformungen" formen 1680840
lauf "Grenzfaelle, -O0"            formen 1680840 -O0

# Veraltete Formel: derselbe Text mit Divisor 20 verschiebt die Grenze von 203 auf 406.
for d in 10 20; do
  cat > "$TMP/d.lyx" <<LYX
import std.io;
type Raw = int64 range -1000..1000;
@accuracy(abs: 0.000001, rel: 0.0)
@numeric(mode: precision, bits: 53)
fn degrees(raw: Raw): f64 { var x: num := raw as num; return (x / $d) as f64; }
fn main(): int64 {
  var v: int64 := -1000;
  while (v <= 1000) {
    var raw: Raw := v;
    @decision(exact) if (degrees(raw) >= 20.3) { PrintInt(v); return 0; }
    v := v + 1;
  }
  return 1;
}
LYX
  erg="$("$LYXC" "$TMP/d.lyx" --std-path="$ROOT" -o "$TMP/d" > "$TMP/bau.log" 2>&1 && "$TMP/d")"
  soll=$((203 * d / 10))
  if [ "$erg" = "$soll" ]; then ok "Divisor $d: Grenze $soll"; else no "Divisor $d" "erg=$erg"; fi
done

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
