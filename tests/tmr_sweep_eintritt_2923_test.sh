#!/usr/bin/env bash
# tests/tmr_sweep_eintritt_2923_test.sh -- Sweep der globalen @redundant-Variablen am
# Funktionseintritt (#2923, Ersatz fuer den periodischen Sweep; siehe Issue). Abnahme:
# Kopie B einer globalen Variable verfaelschen, NICHT lesen, einen Funktionseintritt
# abwarten, dann die Kopie direkt lesen -> geheilt (11). Gegenprobe ohne Schalter: sie
# bleibt verfaelscht (5). Der Ereigniszaehler #2914 zaehlt jede Heilung genau einmal.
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
  [ -n "$2" ] && args+=("$2")
  if ! "$LYXC" "${args[@]}" "$TMP/c.lyx" -o "$TMP/c.$1" >"$TMP/c.$1.err" 2>&1; then no "$1" "uebersetzt nicht: $(head -c 160 "$TMP/c.$1.err")"; return; fi
  got="$("$TMP/c.$1" 2>/dev/null | tr '\n' ' ')"
  if [ "$got" = "$4 " ]; then ok "$1"; else no "$1" "got='$got' want='$4'"; fi
}

Q1='import src.std.io;
import std.safety;
@redundant var g: int64 := 11;
fn touch() { }
fn main(): int64 {
  var p: int64 := @g;
  poke64(p + 4096, 5);
  touch();
  PrintLn(peek64(p + 4096));
  PrintLn(tmr_korrigiert());
  return 0;
}'
lauf gegenprobe-ohne-schalter "" "$Q1" "5 0"
lauf abnahme-eintritt-heilt "--tmr-sweep=funktion" "$Q1" "11 1"

# zwei globale Variablen, je eine verfaelschte Kopie: zwei Heilungen, Zaehler 2
Q2='import src.std.io;
import std.safety;
@redundant var g: int64 := 11;
@redundant var h: int64 := 22;
fn touch() { }
fn main(): int64 {
  var pg: int64 := @g;
  var ph: int64 := @h;
  poke64(pg + 8192, 5);
  poke64(ph + 4096, 7);
  touch();
  PrintLn(peek64(pg + 8192));
  PrintLn(peek64(ph + 4096));
  PrintLn(tmr_korrigiert());
  return 0;
}'
lauf zwei-globale-zwei-heilungen "--tmr-sweep=funktion" "$Q2" "11 22 2"

# Schalter auf einem IR-Ziel: laut abbrechen, kein Erzeugnis
printf 'import src.std.io;\nfn main(): int64 {\n  return 0;\n}\n' > "$TMP/a.lyx"
if "$LYXC" --std-path="$ROOT" --target=arm64 --tmr-sweep=funktion "$TMP/a.lyx" -o "$TMP/a.bin" >/dev/null 2>"$TMP/a.err"; then no "arm64-abgelehnt" "ohne Fehler"; else
  grep -q "tmr-sweep" "$TMP/a.err" && ok "arm64-abgelehnt" || no "arm64-abgelehnt" "keine Meldung"; fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
