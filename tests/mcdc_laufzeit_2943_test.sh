#!/usr/bin/env bash
# tests/mcdc_laufzeit_2943_test.sh -- Entscheidungszaehler --mcdc-laufzeit (#2943, Teil 1).
# Die Erwartungen sind von Hand gerechnet, nicht aus dem Compiler gelesen:
#   Schleife 5x, if k>2  -> 5 Auswertungen, 2 wahr (k=3,4)
#   if k>100 (nie wahr)  -> 1 Auswertung, 0 wahr   <- die bekannte Luecke
# Die Nummern folgen der Erzeugungsreihenfolge (Entscheidung 0 zuerst). Eine Entscheidung,
# die der Codegen abrollt (4 Kopien einer Schleife), behaelt EINE Nummer: sonst zaehlte
# jede Kopie nur ihren Anteil (alter Stand: 25/25 statt 100/100).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

lauf() { # NAME QUELLE ERWARTET
  printf '%s\n' "$2" > "$TMP/c.lyx"
  if ! "$LYXC" --std-path="$ROOT" --target=linux --mcdc-laufzeit "$TMP/c.lyx" -o "$TMP/c.$1" >"$TMP/c.$1.err" 2>&1; then no "$1" "uebersetzt nicht: $(head -c 160 "$TMP/c.$1.err")"; return; fi
  got="$("$TMP/c.$1" 2>/dev/null | tr '\n' ' ')"
  if [ "$got" = "$3 " ]; then ok "$1"; else no "$1" "got='$got' want='$3'"; fi
}

lauf schleife-und-luecke 'fn main(): int64 {
  var k: int64 := 0;
  var hits: int64 := 0;
  while k < 5 {
    if k > 2 { hits += 1; }
    k += 1;
  }
  var z: int64 := 0;
  if k > 100 { z := 1; }
  PrintLn(hits);
  PrintLn(McdcAuswertungen(0));
  PrintLn(McdcWahr(0));
  PrintLn(McdcAuswertungen(1));
  PrintLn(McdcWahr(1));
  return z;
}' "2 5 2 1 0"

# Abrollung: 100 Durchlaeufe, eine Entscheidung, immer wahr -> 100/100 (nicht 25/25)
lauf abrollung-eine-nummer 'fn main(): int64 {
  var k: int64 := 0;
  while k < 100 {
    if k >= 0 { }
    k += 1;
  }
  PrintLn(McdcAuswertungen(0));
  PrintLn(McdcWahr(0));
  return 0;
}' "100 100"

# Ohne Schalter: der Zugriff ist laut, nicht 0
printf 'fn main(): int64 {\n  PrintLn(McdcAuswertungen(0));\n  return 0;\n}\n' > "$TMP/o.lyx"
if "$LYXC" --std-path="$ROOT" --target=linux "$TMP/o.lyx" -o "$TMP/o.bin" >/dev/null 2>"$TMP/o.err"; then no "ohne-schalter-laut" "ohne Fehler"; else
  grep -q "mcdc-laufzeit" "$TMP/o.err" && ok "ohne-schalter-laut" || no "ohne-schalter-laut" "keine Meldung"; fi

# Ohne Schalter kein Zaehlercode im Erzeugnis (Standardfall unveraendert)
printf 'fn main(): int64 {\n  var k: int64 := 0;\n  if k > 2 { k := 1; }\n  PrintLn(k);\n  return 0;\n}\n' > "$TMP/n.lyx"
"$LYXC" --std-path="$ROOT" --target=linux "$TMP/n.lyx" -o "$TMP/n.bin" >/dev/null 2>&1
if python3 -c "import sys;b=open(sys.argv[1],'rb').read();sys.exit(0 if b.find(bytes([0x4c,0x8b,0x1d]))<0 else 1)" "$TMP/n.bin"; then ok "ohne-schalter-kein-zaehlercode"; else no "ohne-schalter-kein-zaehlercode" "Zaehlercode im Erzeugnis"; fi

# Auf einem IR-Ziel laut abbrechen (der Zaehler ist nur im x86-64-Codegen)
if "$LYXC" --std-path="$ROOT" --target=arm64 --mcdc-laufzeit "$TMP/n.lyx" -o "$TMP/n2.bin" >/dev/null 2>"$TMP/n2.err"; then no "arm64-laut" "ohne Fehler"; else
  grep -q "mcdc-laufzeit" "$TMP/n2.err" && ok "arm64-laut" || no "arm64-laut" "keine Meldung"; fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
