#!/usr/bin/env bash
# tests/methode_set_3273_test.sh — #3273: `Set`, `Map`, `RingBuffer` sind Typ-
# schluesselwoerter, aber als METHODENname gewoehnliche Namen (`fn Set(...)`,
# `q.Set(...)`). Vorher: "Parse error: expected IDENT, got Set".
#
# Geprueft wird die Wirkung (Programm rechnet richtig), und die Gegenseite:
# Typsyntax `Map<..>` und die Ablehnung einer FREIEN Funktion
# `Set` (dort waere der Aufruf `Set(...)` ein Typ) bleiben unveraendert.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

bau() { printf '%s\n' "$1" > "$TMP/c.lyx"; rm -f "$TMP/c"; "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" >"$TMP/log" 2>&1; }
lauf() { # name, erwartet, quelltext
  if ! bau "$3"; then echo "FAIL $1: uebersetzt nicht: $(grep -i 'error' "$TMP/log" | head -2)"; FAIL=$((FAIL+1)); return; fi
  got="$(timeout 10 "$TMP/c" 2>&1 | tr '\n' ' ')"
  if [ "$got" = "$2 " ]; then echo "PASS $1"; PASS=$((PASS+1)); else echo "FAIL $1: erwartet '$2', bekam '$got'"; FAIL=$((FAIL+1)); fi
}

lauf "Methoden Set/Map/RingBuffer, Aufruf mit Empfaenger" "125 7 9" 'import src.std.io;
type Q = class {
  v: int64;
  pub fn Set(i: int64, x: int64) { self.v := i * 100 + x; }
  pub fn Get(): int64 { return self.v; }
  pub fn Map(): int64 { return 7; }
  pub fn RingBuffer(): int64 { return 9; }
};
fn main(): int64 {
  var q: Q := new Q();
  q.Set(1, 25);
  PrintLn(q.Get()); PrintLn(q.Map()); PrintLn(q.RingBuffer());
  return 0;
}'

lauf "Typsyntax Map<K,V> unveraendert neben einer Methode Set" "3 1" 'import src.std.io;
type Q = class { v: int64; pub fn Set(x: int64) { self.v := x; } };
fn main(): int64 {
  var m: Map<int64, int64>;
  m[5] := 3;
  var q: Q := new Q(); q.Set(1);
  PrintLn(m[5]); PrintLn(q.v);
  return 0;
}'

if bau 'import src.std.io;
fn Set(x: int64): int64 { return x; }
fn main(): int64 { return 0; }'; then echo "FAIL freie fn Set: haette abgelehnt werden muessen"; FAIL=$((FAIL+1))
else echo "PASS freie fn Set bleibt abgelehnt"; PASS=$((PASS+1)); fi

echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
