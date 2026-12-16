#!/usr/bin/env bash
# tests/at_directive_inliner_3279_test.sh — #3279: `@bounds_check(false);` als
# Anweisung in einer Funktion, die der Inliner anfasst, stuerzte lyxc ab.
#
# Ursache: NK_AT_DIRECTIVE traegt in c0 den WERT 0/1, keinen Knoten. Baumlaeufe,
# die c0 blind als Kindindex lasen (cg_inlZaehl, cg_klonKnoten, cg_inlRein,
# cg_canaryScan, cg_hatDefer, cg_vecEntkommt, ...), liefen von Knoten 1 aus in
# unbegrenzte Rekursion. Dieselbe Falle wie cg_regScan.
#
# Geprueft wird die WIRKUNG: lyxc kehrt zurueck (kein Signal), das Programm
# rechnet den richtigen Wert. Der Compiler laeuft unter ulimit -v (guard).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

lauf() { # name, erwartete Ausgabe, quelltext
  printf '%s\n' "$3" > "$TMP/c.lyx"; rm -f "$TMP/c"
  "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" >"$TMP/log" 2>&1; rc=$?
  if [ $rc -ne 0 ] || [ ! -x "$TMP/c" ]; then
    echo "FAIL $1: lyxc rc=$rc"; FAIL=$((FAIL+1)); return
  fi
  got="$(timeout 10 "$TMP/c" 2>&1)"
  if [ "$got" = "$2" ]; then echo "PASS $1"; PASS=$((PASS+1))
  else echo "FAIL $1: erwartet '$2', bekam '$got'"; FAIL=$((FAIL+1)); fi
}

HEAD='import src.std.io;'
lauf "wortlicher Repro" "12" "$HEAD
fn f(): int64 { var k: int64 := 11; k := k + 1; @bounds_check(false); return k; }
fn main(): int64 { PrintLn(f()); return 0; }"

lauf "mit Parameter, mehrfach aufgerufen" "$(printf '7\n9')" "$HEAD
fn g(x: int64): int64 { @overflow_check(false); return x + 1; }
fn main(): int64 { PrintLn(g(6)); PrintLn(g(8)); return 0; }" 

lauf "Direktive in Funktion mit Schleife und Array" "10" "$HEAD
fn h(): int64 {
  @bounds_check(false);
  var a: [4]int64;
  var i: int64 := 0;
  while (i < 4) { a[i] := i + 1; i := i + 1; }
  return a[0] + a[1] + a[2] + a[3];
}
fn main(): int64 { PrintLn(h()); return 0; }"

lauf "Direktive vor defer" "5" "$HEAD
fn d(): int64 { @bounds_check(false); defer PrintLn(5); return 1; }
fn main(): int64 { var r: int64 := d(); return 0; }"

echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
