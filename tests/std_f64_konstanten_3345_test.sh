#!/usr/bin/env bash
# tests/std_f64_konstanten_3345_test.sh — F64_MAX und F64_MIN aus std.math.constants
# tragen die IEEE-754-Grenzwerte (#3345).
#
# Gemessen wird das BITMUSTER am Erzeugnis: pokef64 + peek64. Die Sollwerte
# sind von Hand gerechnet (DBL_MAX = 0x7FEFFFFFFFFFFFFF, DBL_MIN normal =
# 2^52 als Bitmuster 0x0010000000000000), nicht aus dem Lauf abgeschrieben.
# Vor dem Fix trug F64_MAX 1e18 (Bitmuster 0x43ABC16D674EC800): der Test
# war rot.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/c.lyx" <<'EOF'
import std.io;
import std.math.constants;
fn bits(v: f64): int64 { var z: int64 := alloc(8); pokef64(z, v); return peek64(z); }
fn main(): int64 {
  PrintLn(bits(F64_MAX));
  PrintLn(bits(F64_MIN));
  return 0;
}
EOF

if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c") >"$TMP/c.log" 2>&1; then
  ulimit -v 4000000
  timeout 20 "$TMP/c" > "$TMP/out" 2>&1
  max="$(sed -n 1p "$TMP/out")"; min="$(sed -n 2p "$TMP/out")"
  # 0x7FEFFFFFFFFFFFFF = 9218868437227405311; 0x0010000000000000 = 4503599627370496
  [ "$max" = 9218868437227405311 ] && ok "F64_MAX = 1.7976931348623157e308 (Bitmuster 0x7FEFFFFFFFFFFFFF)" \
    || no "F64_MAX" "Bitmuster $max, erwartet 9218868437227405311"
  [ "$min" = 4503599627370496 ] && ok "F64_MIN = 2.2250738585072014e-308 (Bitmuster 0x0010000000000000)" \
    || no "F64_MIN" "Bitmuster $min, erwartet 4503599627370496"
else
  no "Uebersetzung" "$(grep -i error "$TMP/c.log" | head -1)"
fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
