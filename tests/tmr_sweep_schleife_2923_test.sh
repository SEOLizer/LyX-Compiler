#!/usr/bin/env bash
# tests/tmr_sweep_schleife_2923_test.sh -- periodischer Sweep der globalen @redundant-
# Variablen an Schleifen-Durchlaeufen (#2923, --tmr-sweep=schleife). Kein Signal, kein
# Funktionseintritt dazwischen: eine Kopie wird verfaelscht, eine Schleife laeuft, dann
# wird die Kopie DIREKT gelesen. Abnahme: nach kurzer Schleife noch verfaelscht (Intervall
# ist ein Intervall, kein Eintritt), nach ausreichend Durchlaeufen geheilt (11, Zaehler 1).
# Gegenprobe ohne Schalter: bleibt verfaelscht (5, 0). Geprueft am Lauf, nicht am Text.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# lauf NAME SCHALTER QUELLE ERWARTET
lauf() {
  printf '%s\n' "$3" > "$TMP/c.lyx"
  local args=(--std-path="$ROOT" --target=linux)
  [ -n "$2" ] && args+=($2)   # Schalter koennen mehrere sein (--tmr-sweep=schleife --tmr-pruefbits)
  if ! "$LYXC" "${args[@]}" "$TMP/c.lyx" -o "$TMP/c.$1" >"$TMP/c.$1.err" 2>&1; then no "$1" "uebersetzt nicht: $(head -c 160 "$TMP/c.$1.err")"; return; fi
  got="$("$TMP/c.$1" 2>/dev/null | tr '\n' ' ')"
  if [ "$got" = "$4 " ]; then ok "$1"; else no "$1" "got='$got' want='$4'"; fi
}

# Kopie B verfaelscht; 10 Durchlaeufe reichen nicht (noch 5), 5000 Durchlaeufe heilen (11).
Q1='import src.std.io;
import std.safety;
@redundant var g: int64 := 11;
fn main(): int64 {
  var p: int64 := @g;
  poke64(p + 4096, 5);
  var i: int64 := 0;
  while (i < 10) { i += 1; }
  PrintLn(peek64(p + 4096));
  while (i < 5000) { i += 1; }
  PrintLn(peek64(p + 4096));
  PrintLn(tmr_korrigiert());
  return 0;
}'
lauf schleife-heilt-nach-durchlaeufen "--tmr-sweep=schleife" "$Q1" "5 11 1"
lauf gegenprobe-ohne-schalter "" "$Q1" "5 5 0"

# Kein Funktionseintritt bringt den Sweep: ein Aufruf zwischen Verfaelschung und Lesen
# heilt nicht (das ist --tmr-sweep=funktion), nur die Schleife.
Q2='import src.std.io;
import std.safety;
@redundant var g: int64 := 11;
fn touch() { }
fn main(): int64 {
  var p: int64 := @g;
  poke64(p + 4096, 5);
  touch();
  PrintLn(peek64(p + 4096));
  return 0;
}'
lauf aufruf-ohne-schleife-heilt-nicht "--tmr-sweep=schleife" "$Q2" "5"

# Zwei Schleifen hintereinander, zwei globale Variablen, je eine verfaelschte Kopie.
Q3='import src.std.io;
import std.safety;
@redundant var g: int64 := 11;
@redundant var h: int64 := 22;
fn main(): int64 {
  var pg: int64 := @g;
  var ph: int64 := @h;
  poke64(pg + 8192, 5);
  poke64(ph + 4096, 7);
  var i: int64 := 0;
  while (i < 3000) { i += 1; }
  PrintLn(peek64(pg + 8192));
  PrintLn(peek64(ph + 4096));
  PrintLn(tmr_korrigiert());
  return 0;
}'
lauf zwei-globale-schleife "--tmr-sweep=schleife" "$Q3" "11 22 2"

# Zusammen mit --tmr-pruefbits: derselbe Befund (Wert und CRC werden vom Sweep geheilt).
lauf schleife-mit-pruefbits "--tmr-sweep=schleife --tmr-pruefbits" "$Q1" "5 11 1"

# Schalter auf einem IR-Ziel: laut abbrechen, kein Erzeugnis
printf 'import src.std.io;\nfn main(): int64 {\n  return 0;\n}\n' > "$TMP/a.lyx"
if "$LYXC" --std-path="$ROOT" --target=arm-cm4 --tmr-sweep=schleife "$TMP/a.lyx" -o "$TMP/a.bin" >/dev/null 2>"$TMP/a.err"; then no "arm-cm4-abgelehnt" "ohne Fehler"; else
  grep -q "tmr-sweep=schleife" "$TMP/a.err" && ok "arm-cm4-abgelehnt" || no "arm-cm4-abgelehnt" "keine Meldung"; fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
