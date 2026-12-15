#!/usr/bin/env bash
# tests/ganzzahldivision_2892_test.sh — Rundungsrichtung von `/` und `%`, die
# abrundende und die euklidische Form in std.feq, und INT64_MIN / -1 unter
# --runtime-checks (#2892). Alle drei Formen nebeneinander: ein Test nur fuer
# "Rest nie negativ" waere bei positivem Divisor auch von FeqFloorMod erfuellt.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
baue() { rm -f "$TMP/c"; (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" $1) >"$TMP/c.log" 2>&1; }

cat > "$TMP/c.lyx" <<'EOF'
import std.io;
import std.feq;
fn zeile(a: int64, b: int64) {
  PrintLn(a / b); PrintLn(a % b);
  PrintLn(FeqFloorDiv(a, b)); PrintLn(FeqFloorMod(a, b));
  PrintLn(FeqEuclidDiv(a, b)); PrintLn(FeqEuclidMod(a, b));
}
fn main(): int64 {
  var mn: int64 := -9223372036854775807 - 1;
  zeile(-7, 2); zeile(-7, -2); zeile(7, -2); zeile(7, 2);
  zeile(7, mn); zeile(-7, mn); zeile(mn, 2); zeile(mn, -2);
  PrintLn(FeqFloorDiv(mn, -1)); PrintLn(FeqEuclidDiv(mn, -1)); PrintLn(FeqEuclidMod(mn, -1));
  return 0;
}
EOF
MN=-9223372036854775808
# je Zeile: a/b a%b floorDiv floorMod euklidDiv euklidMod
SOLL="-3 -1 -4 1 -4 1
3 -1 3 -1 4 1
-3 1 -4 -1 -3 1
3 1 3 1 3 1
0 7 -1 -9223372036854775801 0 7
0 -7 0 -7 1 9223372036854775801
-4611686018427387904 0 -4611686018427387904 0 -4611686018427387904 0
4611686018427387904 0 4611686018427387904 0 4611686018427387904 0
$MN $MN 0"
if baue; then
  got="$(timeout 5 "$TMP/c" | tr '\n' ' ')"
  soll="$(echo "$SOLL" | tr '\n' ' ')"
  if [ "$got" = "$soll" ]; then ok tabelle; else no tabelle "'$got' statt '$soll'"; fi
else no tabelle "compile: $(grep -i error "$TMP/c.log" | head -1)"; fi

fall() { # name, op, dividend, divisor, flag, rc, muster
  printf 'import std.io;\nfn f(a: int64, b: int64): int64 { PrintStr(""c); return a %s b; }\nfn main(): int64 {\n  var mn: int64 := -9223372036854775807 - 1;\n  PrintLn(f(%s, %s));\n  return 0;\n}\n' "$2" "$3" "$4" > "$TMP/c.lyx"
  baue "$5" || { no "$1" "compile: $(grep -i error "$TMP/c.log" | head -1)"; return; }
  got="$( (timeout 5 "$TMP/c") 2>&1 )"; rc=$?
  if [ $rc -eq "$6" ] && echo "$got" | grep -q -- "$7"; then ok "$1"; else no "$1" "rc=$rc '$got'"; fi
}
fall ohne_flag_sigfpe   /  mn -1 ""               136 ""
fall div_mit_flag       /  mn -1 --runtime-checks 1   "division overflow"
fall mod_mit_flag       %  mn -1 --runtime-checks 1   "division overflow"
fall div_anderer_wert   /  mn  1 --runtime-checks 0   "$MN"
fall div_minus_eins     /  7  -1 --runtime-checks 0   "-7"

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
