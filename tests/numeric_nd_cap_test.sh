#!/usr/bin/env bash
# tests/numeric_nd_cap_test.sh — #2846.
#
# NumIntegrateNd ueber der Punktobergrenze (NumNdCheck) muss laut abbrechen,
# knapp darunter muss es rechnen. Ein Lyx-Test kann den Abbruch nicht in-prozess
# pruefen (panic beendet den Prozess), darum wird hier auf Prozessebene gemessen:
# Exitcode, Meldung und der Wert im zulaessigen Bereich.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

bau() { # datei, quelltext
  printf '%s\n' "$2" > "$TMP/$1.lyx"; rm -f "$TMP/$1"
  "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >/dev/null 2>&1
}

PROG='import std.io;
import std.numeric;
import std.alloc;
fn f3(p: int64, d: int64, c: int64): f64 {
  return peekf64(p) * peekf64(p + 8) * peekf64(p + 16);
}
fn main(): int64 {
  var lo: int64 := alloc(24);
  var hi: int64 := alloc(24);
  var j: int64 := 0;
  while (j < 3) { pokef64(lo + j * 8, 0.0); pokef64(hi + j * 8, 1.0); j := j + 1; }
  var v: f64 := NumIntegrateNd(f3, lo, hi, 3, NPERAXIS, 0);
  if (v > 0.124 && v < 0.126) { PrintLn("wert im Bereich"); }
  return 0;
}'

bau ueber "${PROG//NPERAXIS/32}"
bau knapp "${PROG//NPERAXIS/31}"

if [ -x "$TMP/ueber" ]; then
  ausgabe="$( (ulimit -v 4000000; timeout 60 "$TMP/ueber" 2>&1) )"; rc=$?
  if [ "$rc" -ne 0 ]; then ok "d=3, n=32: NumIntegrateNd bricht ab ($rc)"
  else no "d=3, n=32: NumIntegrateNd bricht ab" "rc=0, Ausgabe: $ausgabe"; fi
  if [ "$rc" -lt 128 ]; then ok "d=3, n=32: Abbruch ist kein Signal (rc $rc)"
  else no "d=3, n=32: Abbruch ist kein Signal" "rc=$rc"; fi
  case "$ausgabe" in
    *Obergrenze*) ok "d=3, n=32: Meldung nennt die Obergrenze" ;;
    *) no "d=3, n=32: Meldung nennt die Obergrenze" "$(echo "$ausgabe" | tail -1)" ;;
  esac
else
  no "d=3, n=32: uebersetzt" "lyxc scheitert"
fi

if [ -x "$TMP/knapp" ]; then
  ausgabe="$( (ulimit -v 4000000; timeout 60 "$TMP/knapp" 2>&1) )"; rc=$?
  if [ "$rc" -eq 0 ]; then ok "d=3, n=31: rechnet ohne Abbruch"
  else no "d=3, n=31: rechnet ohne Abbruch" "rc=$rc"; fi
  case "$ausgabe" in
    *"wert im Bereich"*) ok "d=3, n=31: Wert 1/8 im Bereich 0.124..0.126" ;;
    *) no "d=3, n=31: Wert 1/8 im Bereich 0.124..0.126" "$(echo "$ausgabe" | tail -1)" ;;
  esac
else
  no "d=3, n=31: uebersetzt" "lyxc scheitert"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
