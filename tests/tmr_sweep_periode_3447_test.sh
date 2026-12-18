#!/usr/bin/env bash
# tests/tmr_sweep_periode_3447_test.sh -- --tmr-sweep-periode=N (#3447 Punkt 2).
# Wirkung am Lauf: die Sweep-Periode zaehlt Bedingungsauswertungen. Eine Kopie B wird verfaelscht,
# eine while-Schleife mit genau 7 Auswertungen laeuft, dann wird B direkt gelesen.
# Periode 7 heilt am 7. Check (11), Periode 8 und Standard (1024) nicht (5). Dazu: unzulaessige
# Werte und Periode ohne --tmr-sweep=schleife werden laut abgewiesen (rc != 0, Meldung).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# lauf NAME SCHALTER ERWARTET -- uebersetzt Q, startet, vergleicht die Ausgabe
Q='import src.std.io;
import std.safety;
@redundant var g: int64 := 11;
fn main(): int64 {
  var p: int64 := @g;
  poke64(p + 4096, 5);
  var i: int64 := 0;
  while (i < 6) { i += 1; }
  PrintLn(peek64(p + 4096));
  return 0;
}'
printf '%s\n' "$Q" > "$TMP/c.lyx"
lauf() {
  local args=(--std-path="$ROOT" --target=linux)
  [ -n "$2" ] && args+=($2)
  if ! "$LYXC" "${args[@]}" "$TMP/c.lyx" -o "$TMP/c.$1" >"$TMP/c.$1.err" 2>&1; then no "$1" "uebersetzt nicht: $(head -c 160 "$TMP/c.$1.err")"; return; fi
  got="$("$TMP/c.$1" 2>/dev/null | tr '\n' ' ')"
  if [ "$got" = "$3 " ]; then ok "$1"; else no "$1" "got='$got' want='$3'"; fi
}
lauf periode-7-heilt-am-siebten-check "--tmr-sweep=schleife --tmr-sweep-periode=7" 11
lauf periode-8-heilt-noch-nicht "--tmr-sweep=schleife --tmr-sweep-periode=8" 5
lauf standard-heilt-noch-nicht "--tmr-sweep=schleife" 5

# abweis NAME SCHALTER: muss rc != 0 und eine Meldung liefern
# $3 = Stichwort der eigenen Meldung (nicht der unbekannten Option)
abweis() {
  if "$LYXC" --std-path="$ROOT" --target=linux $2 "$TMP/c.lyx" -o "$TMP/x.$1" >/dev/null 2>"$TMP/x.$1.err"; then no "$1" "ohne Fehler uebersetzt"; return; fi
  grep -q -- "$3" "$TMP/x.$1.err" && ok "$1" || no "$1" "keine eigene Meldung: $(head -c 160 "$TMP/x.$1.err")"
}
abweis abgewiesen-null "--tmr-sweep=schleife --tmr-sweep-periode=0" "unbekannter Wert"
abweis abgewiesen-negativ "--tmr-sweep=schleife --tmr-sweep-periode=-3" "unbekannter Wert"
abweis abgewiesen-buchstaben "--tmr-sweep=schleife --tmr-sweep-periode=abc" "unbekannter Wert"
abweis abgewiesen-rest "--tmr-sweep=schleife --tmr-sweep-periode=12x" "unbekannter Wert"
abweis abgewiesen-ueberlauf "--tmr-sweep=schleife --tmr-sweep-periode=2147483648" "unbekannter Wert"
abweis abgewiesen-ohne-schleife "--tmr-sweep-periode=7" "braucht --tmr-sweep=schleife"

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
