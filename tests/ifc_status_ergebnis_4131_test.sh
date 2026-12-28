#!/usr/bin/env bash
# tests/ifc_status_ergebnis_4131_test.sh -- #4131: das Ergebnis eines
# Status-Syscalls ist keine unbekannte Herkunft; was er in Puffer schreibt,
# bleibt es.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: $2"; FAIL=1; }
cd "$TMP" || exit 1
lauf() {   # lauf NAME RUMPF -> log
  printf '%s\n' '@confidential' 'type G = pchar;' 'import std.alloc;' 'fn main(): int64 {' '  var buf: int64 := alloc(64);' "$2" '  return 0;' '}' > p.lyx
  (ulimit -v 8000000; timeout 300 "$LYXC" p.lyx --std-path="$ROOT" --flow=explicit -o p > log 2>&1)
}
leer() { lauf "$1" "$2"; if grep -q 'IFC-Profil' log && ! grep -q '^LYX-FLOW' log; then ok "$1"; else nok "$1" "$(grep -m2 'LYX\|error' log)"; fi; }
meldet() { lauf "$1" "$2"; if grep -q "^LYX-FLOW-$3 " log; then ok "$1"; else nok "$1" "$(grep -m2 'LYX\|error' log)"; fi; }
leer status_sendto  '  PrintInt(sys_sendto(3, "x"c, 1, 0, 0, 0));'
leer status_connect '  PrintInt(sys_connect(3, 0, 16));'
leer anzahl_read    '  PrintInt(sys_read(0, buf as pchar, 63));'
meldet puffer_von_read '  var n: int64 := sys_read(0, buf as pchar, 63); PrintStr(buf as pchar);' 004
meldet mmap_bleibt     '  PrintStr(mmap(0, 4096, 1, 2, 3, 0) as pchar);' 004
meldet geheimnis_als_argument '  var g: G := "g"c; PrintInt(sys_sendto(3, g, 1, 0, 0, 0));' 001
[ $FAIL = 0 ] && echo "ALL PASS"
exit $FAIL
