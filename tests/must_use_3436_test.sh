#!/usr/bin/env bash
# tests/must_use_3436_test.sh — #3436: @must_use (verworfener Rueckgabewert
# wird gemeldet) und `discard f();` (ausdruecklich verwerfen); dazu die
# #3224-Entscheidung (Wahrheitswert und Ganzzahl) und die #3399-Reste
# (typisierte con, Array-Element).
#
# Vor dem Fix: `@must_use` war ein unbekanntes Attribut (Parse error), `discard`
# ein Bezeichner, der Wert von `var c: bool := n;` ging still durch, und
# `con X: uint8 := 300;` sowie `a[1] := 300` kuerzten still. Jede Pruefung hier
# misst den Zustand am Erzeugnis bzw. an der Meldung (Zeile und Text) und
# verlangt die Gegenseite: die richtige Stelle meldet, die falsche schweigt.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1

# kompiliere NAME QUELLE [zusaetzliche Argumente]: Ausgabe in MSG, Exitcode in RC
kompiliere() {
  local name="$1" src="$2"; shift 2
  printf '%s\n' "$src" > "$TMP/$name.lyx"
  MSG="$(timeout 120 "$LYXC" --std-path="$ROOT" "$@" "$TMP/$name.lyx" -o "$TMP/$name" 2>&1)"; RC=$?
}
# meldet ZEILE TEXT: es gibt eine Warnung (hinweis oder warning) in dieser Zeile mit TEXT
meldet() { printf '%s\n' "$MSG" | grep -E "^(hinweis|warning)\(line $1\).*$2" >/dev/null; }
# schweigt ZEILE TEXT: keine solche Warnung in dieser Zeile
schweigt() { ! meldet "$1" "$2"; }

# --- 1. @must_use an einer freien Funktion -------------------------------
A='@must_use
fn Fehler(x: int64): int64 { return x + 1; }
fn Ohne(x: int64): int64 { return x + 2; }

fn main(): int64 {
  Fehler(3);
  discard Fehler(4);
  Ohne(5);
  var r: int64 := Fehler(5);
  return r;
}'
kompiliere a "$A"
if [ $RC -eq 0 ] && meldet 6 "Fehler" && schweigt 7 "Fehler" && schweigt 9 "Fehler"; then
  ok "must_use: verworfen (Zeile 6) gemeldet, discard (7) und Zuweisung (9) still"
else no "must_use Meldung" "rc=$RC: $MSG"; fi
if ! meldet 8 "Ohne"; then ok "ohne Attribut: verworfener Aufruf still (Zeile 8)"
else no "ohne Attribut" "Ohne wird gemeldet"; fi
# Wirkung: der Wert kommt unveraendert zurueck (Fehler(5) = 6)
timeout 20 "$TMP/a" >/dev/null 2>&1; rc=$?
if [ $rc -eq 6 ]; then ok "must_use: Programm liefert 6 (Wert unveraendert)"
else no "must_use Wert" "exit $rc, erwartet 6"; fi

# --- 2. Stdlib-Funktion mit Fehlerwert (std/fs.lyx Mkdir) ----------------
S='import std.fs;
fn main(): int64 {
  Mkdir("/nonexistent_3436/y", 493);
  discard Mkdir("/nonexistent_3436/z", 493);
  return 0;
}'
kompiliere s "$S"
if [ $RC -eq 0 ] && meldet 3 "Mkdir" && schweigt 4 "Mkdir"; then
  ok "stdlib: Mkdir verworfen gemeldet (3), discard still (4)"
else no "stdlib Mkdir" "rc=$RC: $MSG"; fi

# --- 3. Attribut-Lage und discard-Form: Fehler, nicht still --------------
kompiliere e1 '@must_use
struct T { v: int64; }
fn main(): int64 { return 0; }'
if [ $RC -ne 0 ] && printf '%s\n' "$MSG" | grep -q "@must_use: nur an einer freien Funktion"; then
  ok "@must_use an struct: Fehler"
else no "@must_use struct" "rc=$RC"; fi

kompiliere e2 'fn F(x: int64): int64 { return x; }
fn main(): int64 {
  discard F;
  return 0;
}'
if [ $RC -ne 0 ] && printf '%s\n' "$MSG" | grep -q "discard: nur ein Funktionsaufruf"; then
  ok "discard ohne Aufruf: Fehler"
else no "discard ohne Aufruf" "rc=$RC"; fi

kompiliere e3 'fn main(): int64 {
  @must_use
  fn Innen(): int64 { return 1; }
  return 0;
}'
if [ $RC -ne 0 ] && printf '%s\n' "$MSG" | grep -q "@must_use"; then
  ok "@must_use an geschachtelter Funktion: Fehler"
else no "@must_use geschachtelt" "rc=$RC"; fi

# --- 4. .lyu-Deklaration traegt das Attribut -----------------------------
mkdir -p "$TMP/lu" "$TMP/nur"
printf '%s\n' '@must_use
pub fn Fehler(x: int64): int64 { return x + 1; }' > "$TMP/lu/mu.lyx"
timeout 120 "$LYXC" --std-path="$ROOT" --compile-unit "$TMP/lu/mu.lyx" -o "$TMP/nur/mu.lyu" >/dev/null 2>&1
printf '%s\n' 'import mu;' 'fn main(): int64 {' '  Fehler(3);' '  return 0;' '}' > "$TMP/imp.lyx"
MSG="$(timeout 120 "$LYXC" --std-path="$ROOT" -I "$TMP/nur" "$TMP/imp.lyx" -o "$TMP/imp" 2>&1)"; RC=$?
if meldet 3 "Fehler"; then ok ".lyu: @must_use wandert in die Deklaration und wirkt beim Import"
else no ".lyu @must_use" "rc=$RC: $MSG"; fi

# --- 5. #3224: Wahrheitswert und Ganzzahl (Init/Argument: Warnung, Bedingung: still)
W='fn main(): int64 {
  var n: int64 := 5;
  var c: bool := n;
  if (n) { return 1; }
  var b: bool := true;
  var k: int64 := b;
  return k;
}'
kompiliere w "$W"
if [ $RC -eq 0 ] && meldet 3 "#3224" && schweigt 4 "#3224" && meldet 6 "#3224"; then
  ok "#3224: bool := int64 (3) und int64 := bool (6) gemeldet, Bedingung (4) still"
else no "#3224" "rc=$RC: $MSG"; fi

# --- 6. #3399-Reste: typisierte con und Array-Element --------------------
kompiliere c1 'con X: uint8 := 300;
con Y: uint8 := 200;
fn main(): int64 { return X + Y; }'
if [ $RC -eq 0 ] && meldet 1 "#3399" && schweigt 2 "#3399"; then
  ok "#3399: con X: uint8 := 300 gemeldet (1), 200 still (2)"
else no "#3399 con" "rc=$RC: $MSG"; fi

kompiliere c2 'fn main(): int64 {
  var a: uint8[4];
  a[1] := 300;
  a[2] := 200;
  return a[1];
}'
if [ $RC -eq 0 ] && meldet 3 "#3399" && schweigt 4 "#3399"; then
  ok "#3399: a[1] := 300 gemeldet (3), 200 still (4)"
else no "#3399 Array" "rc=$RC: $MSG"; fi

echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
