#!/usr/bin/env bash
# tests/move_behandler_4044_test.sh -- #4044: ein Signalbehandler, der waehrend eines
# `move` dasselbe Ziel schreibt, zaehlt als Abweichung (Entscheidung, speicherregionen-2908
# §9). gdb stellt SIGALRM an jeder Befehlsgrenze des move zu. Beide Seiten: es gibt
# Grenzen mit Abweichung (MoveFehler 1, mit TMR je abweichender Kopie) und Grenzen ohne (vor dem Schreiben, nach der
# Pruefung).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
command -v gdb >/dev/null 2>&1 || { echo "SKIP: gdb fehlt"; exit 0; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
printf 'region SRAM size=65536\n' > "$TMP/p.txt"
for red in "" "@redundant "; do
  cat > "$TMP/p.lyx" <<LYX
unit main;
import std.io;
import std.signals;
${red}var g: int64 region SRAM := 1;
var marke: int64 := 0;
fn h(s: int64) { g := 9; }
fn main(): int64 {
  SignalSet(SIGALRM, h as int64);
  var x: int64 := 42;
  SignalSendSelf(SIGTRAP);
  move x to g;
  marke := 74565;
  PrintLn(MoveFehler());
  return 0;
}
LYX
  name="${red:-ohne-tmr}"
  if ! "$LYXC" --std-path="$ROOT" --speicherprofil="$TMP/p.txt" "$TMP/p.lyx" -o "$TMP/p" >"$TMP/cc" 2>&1; then
    echo "FAIL $name: $(grep -i error "$TMP/cc" | head -1)"; FAIL=$((FAIL+1)); continue
  fi
  { echo 'run >/dev/null'; i=0; while [ $i -lt 1500 ]; do echo 'x/i $pc'; echo 'stepi'; i=$((i+1)); done; } > "$TMP/spur.gdb"
  ( ulimit -v 3000000; timeout 200 gdb -batch -nx -x "$TMP/spur.gdb" "$TMP/p" >"$TMP/spur" 2>&1 )
  n="$(grep '^=> ' "$TMP/spur" | awk '/\$0x12345/{print NR; gef=1; exit} END{if(!gef) print "OHNE_MARKE"}')"
  if [ "$n" = OHNE_MARKE ]; then echo "FAIL $name: Marke nicht erreicht"; FAIL=$((FAIL+1)); continue; fi
  : > "$TMP/erg"
  for k in $(seq 0 $n); do
    echo "run >>$TMP/erg"
    [ $k -gt 0 ] && echo "stepi $k"
    echo 'signal SIGALRM'
  done > "$TMP/lauf.gdb"
  ( ulimit -v 3000000; timeout 250 gdb -batch -nx -x "$TMP/lauf.gdb" "$TMP/p" >"$TMP/log" 2>&1 )
  max=1; [ -n "$red" ] && max=3   # je abweichender Zelle eine
  eins=$(grep -cx "[1-$max]" "$TMP/erg"); null=$(grep -cx 0 "$TMP/erg"); alle=$(wc -l < "$TMP/erg")
  if [ $eins -ge 1 ] && [ $null -ge 1 ] && [ $((eins+null)) = $alle ] && [ $alle = $((n+1)) ]; then
    echo "PASS $name ($eins mit, $null ohne Abweichung)"; PASS=$((PASS+1))
  else echo "FAIL $name: $eins/$null von $alle (Grenzen $((n+1)))"; FAIL=$((FAIL+1)); fi
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
