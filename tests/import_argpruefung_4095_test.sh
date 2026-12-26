#!/usr/bin/env bash
# tests/import_argpruefung_4095_test.sh -- #4095: importierte Methoden pruefen Argumente wie
# lokale, und Parameter mit Einheit pruefen die Dimension ueber die Unit-Grenze.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
mkdir -p "$TMP/u"; cd "$TMP" || exit 1
printf '%s\n' 'unit u.k;' 'pub dim L;' 'pub dim Z;' 'pub utype M: L = 1;' 'pub utype Kg: Z = 1;' \
  'pub type K = class { pub fn m(a: int64): int64 { return a; } pub fn d(a: M): int64 { return 2; } };' \
  'pub fn d(a: M): int64 { return 1; }' > u/k.lyx
prog() { printf '%s\n' 'import u.k;' 'fn main(): int64 { var k: K := new K(); var s: pchar := "a"c; var g: Kg := 1; var h: M := 2;' "  $1" '  return 0; }' > p.lyx; rm -f p; "$LYXC" p.lyx --std-path="$ROOT" -o p > log 2>&1; }
nein() { if prog "$2" || [ -x p ]; then fail "$1: angenommen"; elif grep -q "$3" log; then pass "$1"; else fail "$1: $(grep -m1 error log)"; fi; }
nein "Methode: pchar an int64" 'PrintLn(k.m(s));' "Argument"
nein "freie Funktion: Kg an M" 'PrintLn(d(g));' "Dimension"
nein "Methode: Kg an M" 'PrintLn(k.d(g));' "Dimension"
prog 'PrintLn(k.m(40) + d(h) + k.d(h) + d(3));'; [ -x p ] && [ "$(./p)" = 44 ] && pass "gueltige Aufrufe laufen" || fail "gueltig: $(grep -m1 error log)"
echo "Summary: $FAIL FAIL"; [ $FAIL = 0 ]
