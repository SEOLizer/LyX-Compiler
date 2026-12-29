#!/usr/bin/env bash
# tests/arm_cm_exitcode_4149_test.sh -- #4149: exit(n) und jeder Abbruch endeten
# unter qemu mit rc 1 (SYS_EXIT traegt auf 32-Bit keinen Code).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
command -v qemu-system-arm >/dev/null || { echo "SKIP: qemu-system-arm fehlt"; exit 0; }
FAIL=0
lauf() { # erwarteter rc, Rumpf
  printf 'fn z(): int64 { return 0; }\nfn main(): int64 { %s return 0; }\n' "$2" > "$TMP/c.lyx"
  (ulimit -v 4000000; timeout 120 "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" --target=arm-cm4 -o "$TMP/c.elf") >"$TMP/log" 2>&1 || { echo "FAIL $2: uebersetzt nicht: $(grep -m1 -i error "$TMP/log")"; FAIL=1; return; }
  timeout 8 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel "$TMP/c.elf" </dev/null >/dev/null 2>&1
  local rc=$?
  [ $rc = "$1" ] && echo "PASS rc $1: $2" || { echo "FAIL $2: rc=$rc statt $1"; FAIL=1; }
}
lauf 0 'exit(0);'
lauf 7 'exit(7);'
lauf 134 'var x: int64 := 5 / z(); PrintInt(x);'
lauf 134 'panic("x"c);'
exit $FAIL
