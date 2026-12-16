#!/usr/bin/env bash
# tests/tmr_aktiv_2911_test.sh -- TmrAktiv() (#2911 LF-04): Zahl der @redundant-Globalen der
# aufrufenden Einheit, Gegenstueck zu TmrGekippt(). Erwartungen von Hand gezaehlt:
# 0, 1 und 3 Variablen geben 0, 1, 3 -- drei verschiedene Werte, damit ein falsch zaehlender
# Compiler nicht zufaellig passt. Dazu der Bericht: IntegritaetAuswerten(..., TmrAktiv()).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# lauf NAME GLOBALE_DEKLARATIONEN ERWARTET -- Programm, das TmrAktiv() ausgibt und den Bericht
lauf() {
  printf 'import src.std.io;\nimport std.safety;\n%s\nfn main(): int64 {\n  PrintLn(TmrAktiv());\n  var b: Integritaetsbericht := IntegritaetAuswerten(TmrGekippt(), TmrAktiv());\n  PrintLn(b.tmrAktiv);\n  return 0;\n}\n' "$2" > "$TMP/$1.lyx"
  if ! "$LYXC" --std-path="$ROOT" --target=linux "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.out" 2>&1; then no "$1" "uebersetzt nicht: $(head -c 160 "$TMP/$1.out")"; return; fi
  got="$("$TMP/$1" | tr '\n' ' ')"
  if [ "$got" = "$3 $3 " ]; then ok "$1"; else no "$1" "got='$got' want='$3 $3 '"; fi
}

lauf null "var x: int64 := 1;" 0
lauf eins "@redundant var a: int64 := 1;" 1
lauf drei "@redundant var a: int64 := 1;
@redundant var b: int64 := 2;
@redundant var c: int64 := 3;" 3

# Gegenseite: arm64 lehnt TmrAktiv() laut ab
printf 'import src.std.io;\nfn main(): int64 { return TmrAktiv(); }\n' > "$TMP/arm.lyx"
if "$LYXC" --std-path="$ROOT" --target=arm64 "$TMP/arm.lyx" -o "$TMP/arm.bin" >"$TMP/arm.out" 2>&1; then no "arm64-laut-abgelehnt" "ohne Fehler"; else
  if grep -q "TmrAktiv" "$TMP/arm.out"; then ok "arm64-laut-abgelehnt"; else no "arm64-laut-abgelehnt" "keine Meldung"; fi
fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
