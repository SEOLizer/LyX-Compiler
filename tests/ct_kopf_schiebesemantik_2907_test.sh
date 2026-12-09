#!/usr/bin/env bash
# tests/ct_kopf_schiebesemantik_2907_test.sh — #2907
#
# Der Kopf von std/crypto/ct.lyx nannte die Schiebesemantik von VOR #1125 und
# wies sie als "verifiziert" aus: ">> auf int64 emittiert SHR (logisches
# Shift, kein SAR)". Seit dem Fix zu #1125 ist `>>` ARITHMETISCH. Das Gewicht
# lag auf den drei CT-Basisformeln darunter: sie standen als Rezept da und
# liefern woertlich angewandt die INVERTIERTE Maske. Eine invertierte Maske
# gibt in CTSelect den falschen Zweig zurueck -- still, bei identischer
# Laufzeit, also genau unauffaellig.
#
# Der CODE war in Ordnung (alle vier Schiebestellen casten vorher). Es war
# eine Falle fuer den naechsten, der die Formeln uebernimmt -- und bei
# Maskenrezepten ist das der uebliche Weg, wie sie benutzt werden.
#
# Gemessen wird beides: die Sprache (ist `>>` arithmetisch?) UND die Formeln
# in der Fassung, die jetzt im Kopf steht (mit Cast). Dazu die Funktionen
# selbst, beide Seiten je Fall -- ein Test, der nur `CTEqual(7,7) == -1`
# prueft, waere auch von einer Funktion erfuellt, die immer -1 liefert.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1

cat > "$TMP/m.lyx" <<'LYX'
import std.crypto.ct;

fn main(): int64 {
  var neg: int64 := 0 - 5;
  var pos: int64 := 5;

  // Die Sprache selbst: arithmetisch ohne Cast, logisch mit.
  PrintStr("arith="c);   PrintLn(neg >> 63);
  PrintStr("logisch="c); PrintLn(((neg as uint64) >> 63) as int64);

  // Die Formeln in der Fassung, die im Kopf steht -- MIT Cast.
  PrintStr("maskeNegVonNeg="c); PrintLn(0 - (((neg as uint64) >> 63) as int64));
  PrintStr("maskeNegVonPos="c); PrintLn(0 - (((pos as uint64) >> 63) as int64));
  PrintStr("maskeNnegVonPos="c); PrintLn((((pos as uint64) >> 63) as int64) - 1);
  PrintStr("maskeNnegVonNeg="c); PrintLn((((neg as uint64) >> 63) as int64) - 1);

  // Und die alte Kopfformel OHNE Cast, als Gegenprobe: sie ist invertiert.
  PrintStr("altFormelNeg="c); PrintLn(0 - (neg >> 63));

  // Die Funktionen selbst, beide Seiten.
  PrintStr("eqGleich="c);   PrintLn(CTEqual(7, 7));
  PrintStr("eqUngleich="c); PrintLn(CTEqual(7, 8));
  PrintStr("zeroJa="c);     PrintLn(CTIsZero(0));
  PrintStr("zeroNein="c);   PrintLn(CTIsZero(5));
  PrintStr("selA="c);       PrintLn(CTSelect(1, 2, 0 - 1));
  PrintStr("selB="c);       PrintLn(CTSelect(1, 2, 0));
  return 0;
}
LYX
rm -f "$TMP/m.bin"
"$LYXC" "$TMP/m.lyx" -o "$TMP/m.bin" --std-path=. >/dev/null 2>&1
if [ ! -x "$TMP/m.bin" ]; then
  no "#2907 Messprogramm uebersetzt" "kein Erzeugnis"
  echo "---"; echo "PASS=$PASS FAIL=$FAIL"; exit 1
fi
AUS="$("$TMP/m.bin" 2>&1)"
pruef() {
  case "$AUS" in
    *"$2"*) ok "$1" ;;
    *) no "$1" "erwartet '$2' -- Ausgabe: $(printf '%s' "$AUS" | tr '\n' ' ')" ;;
  esac
}
pruef "#2907 >> ist arithmetisch (-5 >> 63 = -1)"            "arith=-1"
pruef "#2907 mit Cast logisch (((-5) as uint64) >> 63 = 1)"  "logisch=1"
pruef "#2907 Kopfformel 'negativ' trifft bei x<0 (-1)"       "maskeNegVonNeg=-1"
pruef "#2907 Kopfformel 'negativ' trifft bei x>=0 NICHT (0)" "maskeNegVonPos=0"
pruef "#2907 Kopfformel 'nicht-negativ' trifft bei x>=0 (-1)" "maskeNnegVonPos=-1"
pruef "#2907 Kopfformel 'nicht-negativ' trifft bei x<0 NICHT (0)" "maskeNnegVonNeg=0"
pruef "#2907 alte Formel ohne Cast ist invertiert (+1)"      "altFormelNeg=1"
pruef "#2907 CTEqual(7,7) = -1"      "eqGleich=-1"
pruef "#2907 CTEqual(7,8) = 0"       "eqUngleich=0"
pruef "#2907 CTIsZero(0) = -1"       "zeroJa=-1"
pruef "#2907 CTIsZero(5) = 0"        "zeroNein=0"
pruef "#2907 CTSelect nimmt bei Maske -1 den ersten Zweig"  "selA=1"
pruef "#2907 CTSelect nimmt bei Maske 0 den zweiten Zweig"  "selB=2"

# Der Kopf darf die alte Semantik nicht mehr behaupten, und nicht als
# "verifiziert" ohne Stand. Historische Angaben bleiben stehen -- geprueft
# wird die BEHAUPTUNG, nicht die Erwaehnung.
if grep -q 'emittiert SHR (logisches Shift, kein SAR)' std/crypto/ct.lyx; then
  no "#2907 ct.lyx behauptet die alte Semantik nicht mehr" "die alte Zeile steht wieder da"
else
  ok "#2907 ct.lyx behauptet die alte Semantik nicht mehr"
fi
if grep -q 'ARITHMETISCH' std/crypto/ct.lyx; then
  ok "#2907 ct.lyx nennt die heutige Semantik"
else
  no "#2907 ct.lyx nennt die heutige Semantik" "kein Wort zur arithmetischen Verschiebung"
fi
# Die Formeln im Kopf muessen den Cast tragen -- ein Rezept, das vom Code
# abweicht, ist schlimmer als keines.
if grep -q 'Sign-Bit negativ:     0 - (((x) as uint64) >> 63)' std/crypto/ct.lyx; then
  ok "#2907 Kopfformeln tragen den Cast"
else
  no "#2907 Kopfformeln tragen den Cast" "die Formel steht ohne 'as uint64'"
fi
# #2907 Teil B: modmath muss seine Laufzeit benennen.
if grep -q 'NICHT konstante Laufzeit' std/modmath.lyx; then
  ok "#2907 std/modmath.lyx benennt seine Laufzeit"
else
  no "#2907 std/modmath.lyx benennt seine Laufzeit" "der Kopf schweigt weiter dazu"
fi

echo "---"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
