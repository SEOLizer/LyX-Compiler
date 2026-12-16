#!/usr/bin/env bash
# tests/fn_integritaet_2911_test.sh -- Funktions-Integritaet (#2911 LF-05/06/07/08/09).
# Erwartungen von Hand gerechnet, nicht aus dem Compiler gelesen:
#   f(3) = 3 * K + 7 mit K = 979140251 = 0x3A5C7E9B  ->  2937420760 (intakt).
#   K steht im Erzeugnis mehrfach (entrollte Schleife). Bit 0 von K auf der Platte kippen, an allen
#   Stellen (Byte 0x9B -> 0x9A): f(3) = 3 * 979140250 + 7 = 2937420757, und die Pruefung muss f als
#   EINE abweichende Funktion finden.
# Zaehler saettigen bei int64-Maximum 9223372036854775807: MAX-2 -> MAX-1 -> MAX -> MAX.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

FN_F='fn f(x: int64): int64 {
  var s: int64 := 0;
  var i: int64 := 0;
  while (i < x) { s := s + 979140251; i += 1; }
  return s + 7;
}'

# uebersetze NAME QUELLE [TARGET] -> $TMP/NAME, Ergebnis in RC
uebersetze() {
  printf '%s\n' "$2" > "$TMP/$1.lyx"
  "$LYXC" --std-path="$ROOT" --target="${3:-linux}" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.out" 2>&1
  RC=$?
}

# kippt Bit 0 von K auf der Platte, an ALLEN Stellen (das Erzeugnis hat K viermal, durch die
# Schleife entrollt; ein einzelner Treffer wuerde nur eine Iteration veraendern). Keine Stelle: Abbruch.
kippen() {
  local n
  n="$(LC_ALL=C grep -obUaP '\x9b\x7e\x5c\x3a' "$1" | wc -l)"
  [ "$n" -ge 1 ] || return 1
  perl -0777 -i -pe 's/\x9b\x7e\x5c\x3a/\x9a\x7e\x5c\x3a/g' "$1"
}

# 1. LF-05/06/08 intakt: keine Abweichung, Zaehler 0, f rechnet korrekt
uebersetze intakt "import src.std.io;
import std.safety;
$FN_F
fn main(): int64 {
  var b: Integritaetsbericht := IntegritaetAuswerten(TmrGekippt(), TmrAktiv());
  PrintLn(b.fnAbweichend);
  PrintLn(b.fnAbweichungen);
  PrintLn(f(GetArgC() + 2));
  var c: Integritaetsbericht := IntegritaetAuswerten(TmrGekippt(), TmrAktiv());
  PrintLn(c.fnAbweichend);
  PrintLn(c.fnAbweichungen);
  return 0;
}"
if [ "$RC" = 0 ] && [ "$("$TMP/intakt" | tr '\n' ' ')" = "0 0 2937420760 0 0 " ]; then ok "intakt-keine-abweichung"; else no "intakt-keine-abweichung" "rc=$RC out=$("$TMP/intakt" | tr '\n' ' ')"; fi

# 2. LF-05/06: ein Bit auf der Platte -> f abweichend, Zaehler je Aufruf +1 (kumuliert)
if kippen "$TMP/intakt"; then
  got="$("$TMP/intakt" | tr '\n' ' ')"
  if [ "$got" = "1 1 2937420757 1 2 " ]; then ok "bit-kipp-erkannt-kumuliert"; else no "bit-kipp-erkannt-kumuliert" "got='$got' want='1 1 2937420757 1 2 '"; fi
else no "bit-kipp-erkannt-kumuliert" "K nicht im Erzeugnis gefunden"; fi

# 3. LF-07: Funktionsumfang waechst um genau eine Funktion
uebersetze umfang0 "import src.std.io;
import std.safety;
$FN_F
fn main(): int64 { var b: Integritaetsbericht := IntegritaetAuswerten(TmrGekippt(), TmrAktiv()); PrintLn(b.fnUeberwacht); PrintLn(f(1)); return 0; }"
uebersetze umfang1 "import src.std.io;
import std.safety;
$FN_F
fn g(x: int64): int64 {
  var s: int64 := 0;
  var i: int64 := 0;
  while (i < x) { s := s + i; i += 1; }
  return s;
}
fn main(): int64 { var b: Integritaetsbericht := IntegritaetAuswerten(TmrGekippt(), TmrAktiv()); PrintLn(b.fnUeberwacht); PrintLn(f(1) + g(3)); return 0; }"
n0="$("$TMP/umfang0" | head -1)"; n1="$("$TMP/umfang1" | head -1)"
if [ -n "$n0" ] && [ "$((n1 - n0))" = 1 ]; then ok "umfang-plus-eins"; else no "umfang-plus-eins" "n0=$n0 n1=$n1"; fi

# 4. LF-09 Saettigung beidseitig: MAX-2 -> MAX-1 (unterhalb nicht gesaettigt), MAX-1 -> MAX, MAX -> MAX
uebersetze saett "import src.std.io;
import std.safety;
$FN_F
fn main(): int64 {
  poke64(@fn_abweichungen_zaehler, 9223372036854775805);
  var a: Integritaetsbericht := IntegritaetAuswerten(TmrGekippt(), TmrAktiv());
  PrintLn(a.fnAbweichungen);
  var b: Integritaetsbericht := IntegritaetAuswerten(TmrGekippt(), TmrAktiv());
  PrintLn(b.fnAbweichungen);
  var c: Integritaetsbericht := IntegritaetAuswerten(TmrGekippt(), TmrAktiv());
  PrintLn(c.fnAbweichungen);
  return 0;
}"
kippen "$TMP/saett" >/dev/null
if [ "$("$TMP/saett" | tr '\n' ' ')" = "9223372036854775806 9223372036854775807 9223372036854775807 " ]; then ok "saettigung-beidseitig"; else no "saettigung-beidseitig" "out=$("$TMP/saett" | tr '\n' ' ')"; fi

# 5. LF-08 eine Auswertung: TMR-Kennzahl und Code-Kennzahl im selben Bericht
uebersetze gemischt "import src.std.io;
import std.safety;
$FN_F
@redundant var g: int64 := 5;
fn main(): int64 {
  var pg: int64 := @g;
  poke64(pg + 4096, 9);
  var b: Integritaetsbericht := IntegritaetAuswerten(TmrGekippt(), TmrAktiv());
  PrintLn(b.tmrGekippt);
  PrintLn(b.fnAbweichend);
  PrintLn(b.tmrKorrigiert);
  return 0;
}"
kippen "$TMP/gemischt" >/dev/null
if [ "$RC" = 0 ] && [ "$("$TMP/gemischt" | tr '\n' ' ')" = "1 1 0 " ]; then ok "bericht-tmr-und-code"; else no "bericht-tmr-und-code" "out=$("$TMP/gemischt" | tr '\n' ' ')"; fi

# 6. Gegenseite: arm64 lehnt FunktionenPruefen laut ab (Meldung nennt den Builtin)
printf 'import src.std.io;\nfn main(): int64 { return FunktionenPruefen(); }\n' > "$TMP/arm.lyx"
if "$LYXC" --std-path="$ROOT" --target=arm64 "$TMP/arm.lyx" -o "$TMP/arm.bin" >"$TMP/arm.out" 2>&1; then no "arm64-laut-abgelehnt" "ohne Fehler"; else
  if grep -q "FunktionenPruefen" "$TMP/arm.out"; then ok "arm64-laut-abgelehnt"; else no "arm64-laut-abgelehnt" "keine Meldung: $(head -c 160 "$TMP/arm.out")"; fi
fi

# 9. Gegenseite win64: der Lader verschiebt Code (PE .reloc), die Pruefsumme waere falsch -> laut abgelehnt
printf 'import src.std.io;\nfn main(): int64 { return FunktionenPruefen(); }\n' > "$TMP/w64.lyx"
if "$LYXC" --std-path="$ROOT" --target=win64 "$TMP/w64.lyx" -o "$TMP/w64.exe" >"$TMP/w64.out" 2>&1; then no "win64-laut-abgelehnt" "ohne Fehler"; else
  if grep -q "FunktionenPruefen" "$TMP/w64.out"; then ok "win64-laut-abgelehnt"; else no "win64-laut-abgelehnt" "keine Meldung: $(head -c 160 "$TMP/w64.out")"; fi
fi

# 8. Register am Aufrufort: FunktionenPruefen() als Mittelargument und in einer Schleife mit lebenden
#    Werten links, rechts und ueber dem Aufruf. Erwartet: 7000009 (h), 126 (acc), 41, 3.
uebersetze reg "import src.std.io;
import std.safety;
fn h(a: int64, b: int64, c: int64): int64 { return a * 1000000 + b * 1000 + c; }
fn main(): int64 {
  var keep: int64 := GetArgC() + 40;
  var acc: int64 := 0;
  var i: int64 := 0;
  while (i < 3) { acc := acc + FunktionenPruefen() + keep + i; i += 1; }
  PrintLn(h(GetArgC() + 6, FunktionenPruefen(), GetArgC() + 8));
  PrintLn(acc);
  PrintLn(keep);
  PrintLn(i);
  return 0;
}"
if [ "$RC" = 0 ] && [ "$("$TMP/reg" | tr '\n' ' ')" = "7000009 126 41 3 " ]; then ok "register-am-aufrufort"; else no "register-am-aufrufort" "rc=$RC out=$("$TMP/reg" | tr '\n' ' ')"; fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
