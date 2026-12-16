#!/usr/bin/env bash
# tests/tmr_pruefbits_sweep_2911_test.sh -- Pruefbytes in der Auswertung (#2911): TmrGekippt
# (nur lesend) und VerifyIntegrity (Sweep) werten die CRC-8-Bytes je Kopie aus, nicht nur
# die Werte, und der Sweep frischt sie beim Heilen auf. Abnahme (Wert, nicht Vorhandensein):
#   - Wert verfaelscht   -> TmrGekippt 1, unveraendert gelesen (5); VerifyIntegrity 1 und
#                           heilt (11); danach TmrGekippt 0.
#   - nur das CRC-Byte falsch (Wert intakt) -> TmrGekippt 1 (vorher 0!); VerifyIntegrity 1
#     frischt das Byte auf den Referenzwert 173 (CRC-8 von 11) auf; danach 0.
#   - 1/1/1 mit einer gueltigen Kopie -> VerifyIntegrity 1, beide Kopien auf 11.
# Gegenprobe ohne Schalter: nur Werte zaehlen, das CRC-Byte existiert nicht (Wert 5 -> 1).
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

Q_WERT='import src.std.io;
import std.safety;
@redundant var g: int64 := 11;
fn main(): int64 {
  var p: int64 := @g;
  poke64(p + 4096, 5);
  PrintLn(TmrGekippt());
  PrintLn(peek64(p + 4096));
  PrintLn(VerifyIntegrity());
  PrintLn(peek64(p + 4096));
  PrintLn(TmrGekippt());
  PrintLn(tmr_korrigiert());
  return 0;
}'
lauf wert-verfaelscht-erkannt-und-geheilt "--tmr-pruefbits" "$Q_WERT" "1 5 1 11 0 1"

# CRC-Byte der Kopie B verfaelscht, Wert intakt. Vor dem Fix zeigte TmrGekippt 0.
Q_CRC='import src.std.io;
import std.safety;
@redundant var g: int64 := 11;
fn main(): int64 {
  var p: int64 := @g;
  PrintLn(peek8(p + 9));
  poke8(p + 9, 0);
  PrintLn(TmrGekippt());
  PrintLn(VerifyIntegrity());
  PrintLn(peek8(p + 9));
  PrintLn(TmrGekippt());
  PrintLn(tmr_korrigiert());
  return 0;
}'
lauf crc-byte-erkannt-aufgefrischt "--tmr-pruefbits" "$Q_CRC" "173 1 1 173 0 0"

# 1/1/1: A gueltig (CRC stimmt), B und C verfaelscht -> Sweep heilt beide zu 11.
Q_111='import src.std.io;
import std.safety;
@redundant var g: int64 := 11;
fn main(): int64 {
  var p: int64 := @g;
  poke64(p + 4096, 5);
  poke64(p + 8192, 7);
  PrintLn(VerifyIntegrity());
  PrintLn(peek64(p + 4096));
  PrintLn(peek64(p + 8192));
  PrintLn(TmrGekippt());
  return 0;
}'
lauf dreifach-verschieden-mit-gueltiger-kopie "--tmr-pruefbits" "$Q_111" "1 11 11 0"

# Gegenprobe ohne Schalter: keine CRC-Bytes, nur Werte; der Sweep zaehlt wie bisher.
lauf gegenprobe-ohne-schalter-nur-werte "" "$Q_WERT" "1 5 1 11 0 1"

# Der Schalter ist nur auf x86-64 umgesetzt: auf arm64 laut ablehnen, kein Erzeugnis.
printf 'import src.std.io;\nfn main(): int64 {\n  return 0;\n}\n' > "$TMP/a.lyx"
if "$LYXC" --std-path="$ROOT" --target=arm64 --tmr-pruefbits "$TMP/a.lyx" -o "$TMP/a.bin" >/dev/null 2>"$TMP/a.err"; then no "arm64-abgelehnt" "ohne Fehler"; else ok "arm64-abgelehnt"; fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
