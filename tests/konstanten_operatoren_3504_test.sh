#!/usr/bin/env bash
# tests/konstanten_operatoren_3504_test.sh — #3504: der Mutationslauf liess
# Operatoren in cg_evalConExpr, cg_foldConst und ir_lower._constWert ueberleben.
# Je Operator eine con und derselbe Ausdruck im Programm, Wert auf drei Zielen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$ROOT/tests/lib/qemu.sh"
ulimit -c 0
T="${TMPDIR:-/tmp}/ko3504.$$"; mkdir -p "$T"; trap 'rm -rf "$T"' EXIT
FAIL=0
printf '%s\n' "0 0
1 1
-6 -6
-7 -7
107 107
93 93
42 42
14 14
2 2
5 5
2 2
7 7
48 48
32 32
-32 -32
2 2
2 2
81 81
1 1
0 0
1 1
1 1
0 0
1 1" > "$T/soll"
for z in x86_64 arm64 riscv; do
  case $z in x86_64) t=""; e="" ;; arm64) t=--target=arm64; e="$QEMU_ARM64" ;; riscv) t=--target=riscv; e="$QEMU_RISCV64" ;; esac
  if [ $z != x86_64 ] && [ -z "$e" ]; then echo "FAIL $z: kein qemu"; FAIL=1; continue; fi
  rm -f "$T/p"
  ( ulimit -v 8000000; "$LYXC" --std-path="$ROOT" $t "$ROOT/tests/mutation_korpus/con_operatoren.lyx" -o "$T/p" ) >"$T/log" 2>&1
  if (cd "$T" && timeout 20 $e ./p >ist 2>&1) && cmp -s "$T/ist" "$T/soll"; then echo "PASS $z"
  else echo "FAIL $z: $(diff "$T/ist" "$T/soll" 2>&1 | head -4 | tr '\n' ' ')"; FAIL=1; fi
  # MIN / -1 und MIN % -1 werden NICHT gefaltet: der Compiler laeuft durch, das
  # Programm bricht mit rc 136 ab (cg_foldConst, #3460).
  for op in / %; do
    printf 'fn main(): int64 { var x: int64 := (-9223372036854775807 - 1) %s -1; PrintInt(x); return 0; }\n' "$op" > "$T/m.lyx"
    rm -f "$T/m"
    ( ulimit -v 8000000; "$LYXC" --std-path="$ROOT" $t "$T/m.lyx" -o "$T/m" ) >"$T/log" 2>&1; brc=$?
    { (cd "$T" && timeout 20 $e ./m) >/dev/null 2>&1; } 2>/dev/null; rc=$?
    if [ $brc = 0 ] && [ $rc = 136 ]; then echo "PASS $z MIN $op -1"; else echo "FAIL $z MIN $op -1: bau=$brc rc=$rc"; FAIL=1; fi
  done
done
exit $FAIL
