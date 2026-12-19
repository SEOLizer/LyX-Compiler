#!/usr/bin/env bash
# tests/bloecke_tiefe_3560_test.sh -- #3560: 2000000 verschachtelte Bloecke
# liefen den Parser-Stack in den Adressraum; ein Speicherlimit beendete den
# Compiler mit SIGSEGV (rc 139), ohne Meldung. Jetzt Deckel von 500 Ebenen
# (wie der Ausdrucksdeckel, ParseExprPrec): laute Meldung, rc 1. Gegenseite:
# 499 Ebenen uebersetzen und laufen.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"; LYXC=$(realpath "$LYXC")
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null
cd "$T" || exit 1

tief() { # $1 = Ebenen
  printf 'unit main;\nfn main(): int64 { var x: int64 := 1; '
  head -c "$1" /dev/zero | tr '\0' '{'; printf 'x := 2; '
  head -c "$1" /dev/zero | tr '\0' '}'; echo ' return x; }'
}
tief 499 > t499.lyx
if "$LYXC" t499.lyx -o t499.bin >/dev/null 2>&1 && [ "$(./t499.bin; echo $?)" = "2" ]; then ok t499
else nok t499 "499 Ebenen nicht uebersetzt/gelaufen"; fi

tief 501 > t501.lyx
out=$("$LYXC" t501.lyx -o t501.bin 2>&1); rc=$?
if [ $rc -eq 1 ] && echo "$out" | grep -qF "Bloecke zu tief verschachtelt"; then ok t501
else nok t501 "rc=$rc"; fi

# Der Fall aus dem Fund: 2000000 Ebenen unter dem Speicherlimit des Fuzz-Laufs
tief 2000000 > t2m.lyx
out=$( (ulimit -v 4000000; "$LYXC" t2m.lyx -o t2m.bin 2>&1); echo "rc=$?" ); rc=${out##*rc=}
if [ "$rc" = "1" ] && echo "$out" | grep -qF "Bloecke zu tief verschachtelt"; then ok block-2000000
else nok block-2000000 "rc=$rc (Signal waere >= 128)"; fi

echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
