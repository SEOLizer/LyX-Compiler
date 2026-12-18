#!/usr/bin/env bash
# tests/tmr_sweep_lokal_3288_test.sh -- --tmr-sweep=schleife heilt auch @redundant-LOKALE (#3288 Punkt 2).
# Bis 1.3.6C sweepte der Schleifen-Sweep nur Globale. Gemessen wird die WIRKUNG am Lauf, wie in
# tests/tmr_sweep_schleife_2923_test.sh: eine Kopie (B, @k + 8) wird verfaelscht, eine Schleife laeuft,
# dann wird die Kopie DIREKT gelesen -- nach 10 Durchlaeufen noch verfaelscht (Intervall, kein Eintritt),
# nach 5000 geheilt. Gegenseiten: ohne Schalter bleibt sie verfaelscht; der Sweep stuetzt sich nur auf
# Lokale im Gueltigkeitsbereich (eine erst nach der Schleife deklarierte oder in einem beendeten Block
# liegende darf weder aufgefrischt noch zum Abbruch fuehren); die Bilanz von --verify-tmr aendert sich
# durch den Sweep nicht.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

lauf() { # NAME SCHALTER QUELLE ERWARTET
  printf '%s\n' "$3" > "$TMP/c.lyx"
  local args=(--std-path="$ROOT" --target=linux)
  [ -n "$2" ] && args+=($2)
  if ! "$LYXC" "${args[@]}" "$TMP/c.lyx" -o "$TMP/c.$1" >"$TMP/c.$1.err" 2>&1; then no "$1" "uebersetzt nicht: $(grep -h error "$TMP/c.$1.err" | head -1)"; return; fi
  got="$("$TMP/c.$1" 2>/dev/null | tr '\n' ' ')"
  if [ "$got" = "$4 " ]; then ok "$1"; else no "$1" "got='$got' want='$4'"; fi
}

Q='import src.std.io;
fn main(): int64 {
  @redundant var k: int64 := 11;
  var p: int64 := @k;
  poke64(p + 8, 5);
  var i: int64 := 0;
  while (i < 10) { i += 1; }
  PrintLn(peek64(p + 8));
  while (i < 5000) { i += 1; }
  PrintLn(peek64(p + 8));
  return 0;
}'
lauf lokal-geheilt "--tmr-sweep=schleife" "$Q" "5 11"
lauf lokal-geheilt-pruefbits "--tmr-sweep=schleife --tmr-pruefbits" "$Q" "5 11"
lauf lokal-ohne-schalter "" "$Q" "5 5"

# Global und lokal zugleich: beide werden geheilt
lauf global-und-lokal "--tmr-sweep=schleife" 'import src.std.io;
@redundant var g: int64 := 21;
fn main(): int64 {
  @redundant var k: int64 := 11;
  var pk: int64 := @k;
  var pg: int64 := @g;
  poke64(pk + 8, 5);
  poke64(pg + 4096, 6);
  var i: int64 := 0;
  while (i < 5000) { i += 1; }
  PrintLn(peek64(pk + 8));
  PrintLn(peek64(pg + 4096));
  return 0;
}' "11 21"

# Gueltigkeitsbereich: erst die Schleife, dann die Variable; ein beendeter Block mit einer
# @redundant-Lokalen; beides darf den Sweep nicht stoeren (kein Abbruch, Ergebnis stimmt).
lauf bereich-nach-und-vor-der-schleife "--tmr-sweep=schleife" 'import src.std.io;
fn main(): int64 {
  if (GetArgC() > 0) {
    @redundant var inner: int64 := 3;
    PrintLn(inner + 0);
  }
  var i: int64 := 0;
  while (i < 5000) { i += 1; }
  @redundant var spaet: int64 := 9;
  PrintLn(spaet + 0);
  var j: int64 := 0;
  while (j < 5000) { j += 1; }
  PrintLn(spaet + 0);
  return 0;
}' "3 9 9"

# Bilanz: der Sweep ist kein Lesezugriff -- gleiche Zahl mit und ohne Schalter
bilanz() {
  printf '%s\n' "$2" > "$TMP/v.lyx"
  "$LYXC" --std-path="$ROOT" --target=linux --verify-tmr $3 "$TMP/v.lyx" -o "$TMP/v" 2>&1 | sed -n 's/^TMR:.* \([0-9]*\) gevotete.*/\1/p'
}
QB='fn main(): int64 { @redundant var k: int64 := 7; var a: int64 := k; var i: int64 := 0; while (i < 2000) { i += 1; } return a - 7; }'
b0=$(bilanz x "$QB" ""); b1=$(bilanz x "$QB" "--tmr-sweep=schleife")
if [ -n "$b0" ] && [ "$b0" = "$b1" ] && [ "$b0" = 1 ]; then ok bilanz-unveraendert; else no bilanz-unveraendert "ohne=$b0 mit=$b1 erwartet 1"; fi
echo "PASS=$PASS FAIL=$FAIL"; [ "$FAIL" -eq 0 ]
