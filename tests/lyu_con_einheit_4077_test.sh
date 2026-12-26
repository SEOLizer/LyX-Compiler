#!/usr/bin/env bash
# tests/lyu_con_einheit_4077_test.sh -- #4077: `pub con E: Cm := 1.5` behaelt ueber
# .lyu (Quelle entfernt) seine Einheit. Werte je Ziel, x86 ohne und mit Objektcode.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
# arm64/riscv64: utype-con ueber Units weist ir_lower noch ab (#3894).
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
printf '%s\n' 'unit e;' 'pub dim L;' 'pub utype M: L = 1;' 'pub utype Cm: L = 0.01;' \
  'pub type A = Cm;' 'pub con E: Cm := 1.5;' 'pub con I: Cm := 2;' 'pub con N: Cm := -1.5;' 'pub con B: Cm := 1.5 + 0.5;' 'pub con V: A := 3.0;' > "$TMP/e.lyx"
printf 'import e;\nfn main(): int64 { var x: M := E; PrintLn(x as f64); x := I; PrintLn(x as f64); x := N; PrintLn(x as f64); x := B; PrintLn(x as f64); x := V; PrintLn(x as f64); PrintLn(E as f64); return 0; }\n' > "$TMP/m.lyx"
W="0.015000 0.020000 -0.015000 0.020000 0.030000 1.500000"
lauf() { # name, ziel-option, qemu, compile-optionen
  local d="$TMP/$1"; mkdir "$d"; cp "$TMP/e.lyx" "$TMP/m.lyx" "$d/"
  (cd "$d" && "$LYXC" e.lyx --compile-unit $2 $4 --std-path="$ROOT" -o e.lyu) > "$d/c.log" 2>&1
  rm "$d/e.lyx"
  (cd "$d" && "$LYXC" m.lyx $2 -I . --std-path="$ROOT" -o p) >> "$d/c.log" 2>&1
  local o; o="$(cd "$d" && echo $( (timeout 20 $3 ./p) 2>&1))"
  if [ "$o" = "$W" ]; then echo "PASS $1"; else echo "FAIL $1: [$o] $(grep -iE 'error|lyxc:' "$d/c.log" | head -3)"; FAIL=$((FAIL+1)); fi
}
lauf x86 "" "" ""
lauf x86-objcode "" "" --with-objcode
[ $FAIL = 0 ] && echo "ALL PASS" || { echo "$FAIL FAIL"; exit 1; }
