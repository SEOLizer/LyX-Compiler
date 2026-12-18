#!/usr/bin/env bash
# tests/nullpruefung_peekpoke_3504_test.sh — #3504: der Mutationslauf konnte die
# Null-Pruefung von poke64 entfernen, ohne dass ein Test es merkte. Jede
# peek/poke-Breite einzeln, mit --runtime-checks auf allen drei Zielen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$ROOT/tests/lib/qemu.sh"
ulimit -c 0
T="${TMPDIR:-/tmp}/np3504.$$"; mkdir -p "$T"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
for z in x86_64 arm64 riscv; do
  case $z in x86_64) t=""; e="" ;; arm64) t=--target=arm64; e="$QEMU_ARM64" ;; riscv) t=--target=riscv; e="$QEMU_RISCV64" ;; esac
  if [ $z != x86_64 ] && [ -z "$e" ]; then echo "FAIL $z: kein qemu"; FAIL=1; continue; fi
  for z2 in "peek8(z)" "peek16(z)" "peek32(z)" "peek64(z)" "poke8(z, 1)" "poke16(z, 1)" "poke32(z, 1)" "poke64(z, 1)"; do
    printf 'fn main(): int64 { var z: int64 := 0; %s; PrintStr("weiter"); return 0; }\n' "$z2" > "$T/n.lyx"
    rm -f "$T/n"
    ( ulimit -v 8000000; "$LYXC" --std-path="$ROOT" $t --runtime-checks "$T/n.lyx" -o "$T/n" ) >"$T/log" 2>&1
    aus="$( (cd "$T" && timeout 20 $e ./n) 2>&1 )"; rc=$?
    if [ "$rc" = 1 ] && [ "$aus" = "null pointer" ]; then PASS=$((PASS+1))
    else echo "FAIL $z $z2: rc=$rc $aus"; FAIL=$((FAIL+1)); fi
  done
done
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
