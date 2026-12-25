#!/usr/bin/env bash
# tests/num_precision24_3655_test.sh — #3655: precision 24, jede Operation
# einmal auf 24 Bit gerundet; degrees bitgleich zur Referenz, 832 ausserhalb.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
CSV="$ROOT/tests/data/num/degrees.csv"
bau() { "$LYXC" "$1" --std-path="$ROOT" -o "$2" "${@:3}" > "$TMP/log" 2>&1; }

# Als alleiniger Weg beim Vertrag 1e-6: NUM003 mit 832.
sed -e 's/@PROFIL@/@numeric(mode: precision, bits: 24)/' -e 's/@M@/3/' -e 's/@E@/f[4]/' \
  "$ROOT/tests/num_degrees_lauf.lyx.in" > "$TMP/s.lyx"
bau "$TMP/s.lyx" "$TMP/s"
grep -qF NUM003 "$TMP/log" && grep -qF "ausserhalb: 832 von 2001" "$TMP/log" && ok "1e-6: NUM003, 832" || no "NUM003" "$(head -8 "$TMP/log")"

# Ausfuehrbar mit weiter Toleranz: Werte bitgleich zur Referenz (p24_m, p24_e).
sed 's/abs: 0.000001, rel: 0.0/abs: 0.001, rel: 0.0/' "$TMP/s.lyx" > "$TMP/w.lyx"
# Zweite, unabhaengige Zaehlung im Programm: |10r - raw| > 10*1e-6 (10r ist exakt).
sed -i 's/    if (degrees(f\[0\]) != soll)/    var res: f64 := degrees(f[0]) * 10.0 - (f[0] as f64);\n    if (res < 0.0) { res := 0.0 - res; }\n    if (res > 0.00001) { aussen := aussen + 1; if (f[5] != 0) { falsch := falsch + 1; } }\n    else if (f[5] != 1) { falsch := falsch + 1; }\n    if (degrees(f[0]) != soll)/' "$TMP/w.lyx"
sed -i 's/  var zeilen: int64 := 0;/  var zeilen: int64 := 0;\n  var aussen: int64 := 0;/; s/  return 0;\n}/X/' "$TMP/w.lyx"
sed -i 's/PrintStr(" falsch "c); PrintInt(falsch);/PrintStr(" falsch "c); PrintInt(falsch); PrintStr(" aussen "c); PrintInt(aussen);/' "$TMP/w.lyx"
for o in --no-opt -O1 -O3; do
  if bau "$TMP/w.lyx" "$TMP/w" "$o"; then
    out="$("$TMP/w" "$CSV")"
    [ "$out" = "zeilen 2001 falsch 0 aussen 832" ] && ok "2001 Werte bitgleich, 832 ausserhalb ($o)" || no "Werte $o" "$out"
  else no "Bau $o" "$(grep -i error "$TMP/log" | head -3)"; fi
done

# Kette: (2^24 + 1) + 1 bleibt 2^24; in double gerechnet waere es 2^24+2.
cat > "$TMP/k.lyx" <<'EOL'
type Raw = int64 range 1..1;
@accuracy(rel: 0.001)
@numeric(mode: precision, bits: 24)
fn f(raw: Raw): f64 { var x: num := 16777216; var y: num := (x + raw as num) + raw as num; return y as f64; }
fn main(): int64 { if (f(1) == 16777216.0) { return 42; } return 1; }
EOL
if bau "$TMP/k.lyx" "$TMP/k" --emit-asm; then
  "$TMP/k"; [ $? -eq 42 ] && ok "Kette rundet je Operation" || no "Kette" "rc"
  asm="$TMP/k.asm"; [ -f "$asm" ] || asm="$TMP/k.s"
  rumpf="$(awk '/^f:|<f>/{an=1} /^main:|<main>/{an=0} an' "$asm")"
  [ "$(printf '%s\n' "$rumpf" | grep -ciw addss)" = 2 ] && [ "$(printf '%s\n' "$rumpf" | grep -ciw addsd)" = 0 ] \
    && ok "zwei addss, kein addsd" || no "Opcodes" "$(printf '%s\n' "$rumpf" | head -40)"
else no "Bau k" "$(grep -i error "$TMP/log" | head -3)"; fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
