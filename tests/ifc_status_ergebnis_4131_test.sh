#!/usr/bin/env bash
# tests/ifc_status_ergebnis_4131_test.sh -- #4131: sys_lseek, sys_dup2 und
# sys_write geben ein Argument bzw. hoechstens ein Argument zurueck; dessen
# unbekannte Herkunft darf am Ergebnis nicht verloren gehen (Grund des Reverts
# von "Status-Ergebnis ist keine unbekannte Herkunft").
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cd "$TMP" || exit 1
meldet() {   # meldet NAME AUSDRUCK
  printf '%s\n' '@confidential' 'type G = pchar;' 'import std.alloc;' 'fn main(): int64 {' \
    '  var buf: int64 := alloc(64);' "  PrintInt($2);" '  return 0;' '}' > p.lyx
  (ulimit -v 8000000; timeout 300 "$LYXC" p.lyx --std-path="$ROOT" --flow=explicit -o p > log 2>&1)
  if grep -q '^LYX-FLOW-004 ' log; then echo "PASS $1"; else echo "FAIL $1: $(grep -m2 'LYX\|error' log)"; FAIL=1; fi
}
meldet lseek 'sys_lseek(3, peek64(buf), 0)'
meldet dup2  'sys_dup2(0, peek64(buf))'
meldet write 'sys_write(1, "x"c, peek64(buf))'
[ $FAIL = 0 ] && echo "ALL PASS"
exit $FAIL
