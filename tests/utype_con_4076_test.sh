#!/usr/bin/env bash
# tests/utype_con_4076_test.sh -- #4076: `C + 5` mit con-Einheit wird abgewiesen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
H='dim L; utype M: L = 1; utype Cm: L = 0.01;
con C: M := 2.0;
type H = class { f: M; };
fn get(): M { var r: M := 1; return r; }
fn main(): int64 { var x: M := C; var a: M[2]; var h: H := new H(); var n: int64 := 3; con K: int64 := 4;'
for e in 'C + 5' '5 + C' 'C - 5' 'C + -5' 'C + 1.5' 'C + n' 'C + K' 'h.f + 5' 'a[0] + 5' 'get() + 5'; do
  printf '%s\n x := %s;\n return 0; }\n' "$H" "$e" > "$TMP/g.lyx"
  rm -f "$TMP/g"
  "$LYXC" "$TMP/g.lyx" --std-path="$ROOT" -o "$TMP/g" > "$TMP/l" 2>&1
  if [ $? != 0 ] && grep -q "dimensionsloser Zahl" "$TMP/l" && [ ! -e "$TMP/g" ]; then echo "PASS weist ab: $e"
  else echo "FAIL $e: $(head -3 "$TMP/l")"; FAIL=$((FAIL+1)); fi
done
printf '%s\n if (C > 0) { x := C * 5; }\n PrintLn(x as f64); x := C / 2 + C; PrintLn(x as f64); x := C + x; PrintLn(x as f64); x := C + C; PrintLn(x as f64);\n return 0; }\n' "$H" > "$TMP/g.lyx"
"$LYXC" "$TMP/g.lyx" --std-path="$ROOT" -o "$TMP/g" > "$TMP/l" 2>&1
o="$(echo $( (ulimit -v 4000000; timeout 20 "$TMP/g") 2>&1))"
if [ "$o" = "10.000000 3.000000 5.000000 4.000000" ]; then echo "PASS gueltige Formen"; else echo "FAIL gueltig -- [$o] $(grep -i error "$TMP/l" | head -2)"; FAIL=$((FAIL+1)); fi
[ $FAIL = 0 ] && echo "ALL PASS" || { echo "$FAIL FAIL"; exit 1; }
