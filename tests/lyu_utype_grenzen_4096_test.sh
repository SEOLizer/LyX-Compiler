#!/usr/bin/env bash
# tests/lyu_utype_grenzen_4096_test.sh -- #4096: eine `.lyu` (ohne Quelle) beschreibt
# utype mit range/wraps/saturates; vorher war die Unit quellpflichtig.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"; . "$ROOT/tests/lib/qemu.sh"; . "$ROOT/tests/lib/ir_ziele.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
mkdir -p "$TMP/u"; cd "$TMP" || exit 1
printf '%s\n' 'unit u.r;' 'pub dim L;' 'pub utype P: L = 1 range -5..100;' 'pub utype W: L = 1 wraps 0..99;' \
  'pub utype S: L = 1 saturates -3..3;' 'pub utype K: L = 1000;' > u/r.lyx
"$LYXC" --compile-unit u/r.lyx -o u/r.lyu --std-path="$ROOT" > log 2>&1 || { fail "compile-unit: $(grep -m1 error log)"; echo "Summary: $FAIL FAIL"; exit 1; }
rm u/r.lyx
printf '%s\n' 'import u.r;' 'fn main(): int64 { var i: int64 := 362; var w: W := i as W; var p: P := 100; var n: P := 0 - 5; var k: K := 2;' \
  '  PrintLn((w as int64) + (p as int64) + (n as int64)); var m: P := k as P; PrintLn(m as int64); return 0; }' > v.lyx
# k = 2000 liegt ausserhalb von P -> Abbruch beim Importeur
"$LYXC" v.lyx --std-path="$ROOT" -o v > log 2>&1
if [ -x v ]; then o="$(./v 2>&1)"; rc=$?; [ $rc != 0 ] && echo "$o" | grep -c "^157$" >/dev/null && echo "$o" | grep -ci "range" >/dev/null && pass "x86: Werte und range-Abbruch aus der .lyu" || fail "x86: rc=$rc [$o]"
else fail "x86: $(grep -m1 error log)"; fi
printf '%s\n' 'import u.r;' 'fn main(): int64 { var s: S := 9 as S; PrintLn(s as int64); return 0; }' > s.lyx
"$LYXC" s.lyx --std-path="$ROOT" -o s > log 2>&1
[ -x s ] && [ "$(./s)" = 3 ] && pass "x86: saturates aus der .lyu" || fail "x86 saturates: [$([ -x s ] && ./s) $(grep -m1 error log)]"
printf '%s\n' 'import u.r;' 'fn main(): int64 { var p: P := 101; return 0; }' > c.lyx
"$LYXC" c.lyx --std-path="$ROOT" -o c > log 2>&1
[ $? != 0 ] && grep -qi "range\|bereich\|grenze" log && pass "konstante Verletzung gemeldet oder beim Lauf" || { [ -x c ] && ! ./c >/dev/null 2>&1 && pass "konstante Verletzung bricht beim Lauf ab" || fail "101 an P 0..100 angenommen"; }
for a in arm64 riscv64; do
  [ $a = arm64 ] && q="$QEMU_ARM64" || q="$QEMU_RISCV64"
  "$LYXC" v.lyx --std-path="$ROOT" --target=$a -o v$a > log 2>&1
  if [ -x v$a ]; then o="$($q ./v$a 2>&1)"; rc=$?; [ $rc != 0 ] && echo "$o" | grep -c "^157$" >/dev/null && ! echo "$o" | grep -cx 2 >/dev/null && pass "$a: Werte, Faktor und range-Abbruch aus der .lyu" || fail "$a: rc=$rc [$o]"
  else fail "$a: $(grep -m1 error log)"; fi
done
echo "Summary: $FAIL FAIL"; [ $FAIL = 0 ]
