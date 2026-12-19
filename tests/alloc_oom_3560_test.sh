#!/usr/bin/env bash
# tests/alloc_oom_3560_test.sh -- #3560: Speichermangel im Compiler-Allokator
# (src/std/alloc.lyx, Arena) endete mit SIGSEGV (rc 139), weil alloc 0 lieferte
# und der Aufrufer auf Adresse 0 schrieb. Jetzt bricht der x86-64-Zweig mit
# Meldung und rc 1 ab. Gemessen: lyxc uebersetzt sich selbst unter einem
# Speicherlimit, das die Arena sprengt (ulimit -v 600000). Geprueft wird rc und
# Meldung, nicht nur das Vorhandensein eines Textes.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"; LYXC=$(realpath "$LYXC")
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
REPO=$(pwd)
cd "$T" || exit 1

out=$( (ulimit -v 600000; "$LYXC" "$REPO/src/lyxc.lyx" --std-path="$REPO" -o selbst.bin 2>&1); echo "rc=$?" )
rc=${out##*rc=}
if [ "$rc" = "1" ] && echo "$out" | grep -qF "alloc: Arena-Chunk nicht zu bekommen" && echo "$out" | grep -qF "Abbruch"; then
  ok oom-arena
else nok oom-arena "rc=$rc (Signal waere >= 128; Meldung fehlt)"; fi

echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
