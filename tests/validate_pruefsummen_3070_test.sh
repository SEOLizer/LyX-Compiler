#!/usr/bin/env bash
# tests/validate_pruefsummen_3070_test.sh -- #3070, #3071, #3072, #3092:
# die Validate-Familie rechnet, statt nur das Format anzusehen.
#
# #3070: LuhnValidate lieferte 1 fuer gueltig -- invertiert gegenueber den
#        uebrigen 24 Units und gegenueber dem Guide. Wer der Konvention folgte
#        ("!= 0 heisst ungueltig"), lehnte jede gueltige Kartennummer ab und
#        nahm jede ungueltige an. LuhnCheckDigit gab zusaetzlich die falsche
#        Pruefziffer: fuer 7992739871 eine 4 statt der 3.
# #3071: 22 von 26 Laender-Validatoren prueften nur Laenge und Zeichenart;
#        VATValidate("DE136695977") lieferte 0, obwohl die Pruefziffer 6 ist.
#        BG und GB gaben im Verteiler sogar pauschal VAT_OK zurueck.
# #3072: std.validate.isbn exportierte ISSNValidate/ISSNCheckDigit ein zweites
#        Mal; beide Units liessen sich nicht gemeinsam importieren.
# #3092: GermanTaxIDValidate wies JEDE Nummer ab -- ausgedachte Quersumme
#        statt ISO 7064 MOD 11,10.
#
# Die Sollwerte stammen nicht aus dieser Bibliothek: sie wurden gegen
# python-stdnum 2.2 gegengerechnet (2256 Nummern, 0 Abweichungen), und die
# beiden MOD-11,10-Verfahren zusaetzlich von Hand nachgerechnet.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

uebersetze() {
  if ! "$LYXC" --std-path=. "$1" -o "$2" > "$2.log" 2>&1; then
    nok "uebersetzt nicht: $(basename "$1") -- $(grep -m1 -iE 'error' "$2.log")"
    return 1
  fi
  return 0
}

cat > "$TMP/vat.lyx" <<'EOF'
unit main;
import std.io;
import std.validate.vat;
fn p(s: pchar) { PrintStr(s); PrintStr(" "c); PrintInt(VATValidate(s)); PrintStr("\n"c); }
fn main(): int64 {
  p("DE136695976"c);
  p("DE813495425"c);
  p("DE111111125"c);
  p("ATU13585627"c);
  p("ATU10223006"c);
  p("NL004495445B01"c);
  p("NL002455799B11"c);
  p("NL123456782B90"c);
  p("SE123456789701"c);
  p("CZ25123891"c);
  p("CZ7103192745"c);
  p("CZ640903926"c);
  p("CZ46505334"c);
  p("SK2022749619"c);
  p("IE6433435F"c);
  p("IE6433435OA"c);
  p("IE8D79739I"c);
  p("IE3628739L"c);
  p("LU15027442"c);
  p("LU10000356"c);
  p("FI20774740"c);
  p("FI09853608"c);
  p("DK13585628"c);
  p("DK25313763"c);
  p("GR094259216"c);
  p("GR023456780"c);
  p("CY10259033P"c);
  p("CY00532445O"c);
  p("HU12892312"c);
  p("HU21376414"c);
  p("RO18547290"c);
  p("RO13548146"c);
  p("SI50223054"c);
  p("SI15012557"c);
  p("HR38192148118"c);
  p("HR69208532837"c);
  p("LV40003521600"c);
  p("LV01010020932"c);
  p("LT119511515"c);
  p("LT100001919017"c);
  p("EE100594102"c);
  p("EE100931558"c);
  p("MT11679112"c);
  p("MT15121333"c);
  p("FR40303265045"c);
  p("FR23334175221"c);
  p("ESB98008204"c);
  p("ES54362315K"c);
  p("ESX2482300W"c);
  p("ESA58818501"c);
  p("GB980780684"c);
  p("GB304787688"c);
  p("GB684760944"c);
  p("BG175074752"c);
  p("BG7523169263"c);
  p("DE136695977"c);
  p("DE813495426"c);
  p("DE111111126"c);
  p("ATU13585628"c);
  p("ATU10223007"c);
  p("NL002455799B12"c);
  p("SE123456789702"c);
  p("SE556194779802"c);
  p("CZ25123892"c);
  p("CZ7103192746"c);
  p("CZ640903927"c);
  p("CZ46505335"c);
  p("SK2022749610"c);
  p("SK2020269114"c);
  p("LU15027443"c);
  p("LU10000357"c);
  p("FI20774741"c);
  p("FI09853609"c);
  p("DK13585629"c);
  p("DK25313764"c);
  p("GR094259217"c);
  p("GR023456781"c);
  p("HU12892313"c);
  p("HU21376415"c);
  p("RO18547291"c);
  p("RO13548147"c);
  p("SI50223055"c);
  p("SI15012558"c);
  p("HR38192148119"c);
  p("HR69208532838"c);
  p("LV40003521601"c);
  p("LV01010020933"c);
  p("LT119511516"c);
  p("LT100001919018"c);
  p("EE100594103"c);
  p("EE100931559"c);
  p("MT11679113"c);
  p("MT15121334"c);
  p("FR40303265046"c);
  p("FR23334175222"c);
  p("ESB98008205"c);
  p("ESA58818502"c);
  p("GB980780685"c);
  p("GB123456789"c);
  p("BG175074753"c);
  return 0;
}
EOF

if uebersetze "$TMP/vat.lyx" "$TMP/vat"; then
  AUS="$("$TMP/vat" 2>&1)"
  # --- Seite 1: jede gueltige Nummer muss 0 liefern
  FEHL=""
  for N in DE136695976 DE813495425 DE111111125 ATU13585627 ATU10223006 NL004495445B01 NL002455799B11 NL123456782B90 SE123456789701 CZ25123891 CZ7103192745 CZ640903926 CZ46505334 SK2022749619 IE6433435F IE6433435OA IE8D79739I IE3628739L LU15027442 LU10000356 FI20774740 FI09853608 DK13585628 DK25313763 GR094259216 GR023456780 CY10259033P CY00532445O HU12892312 HU21376414 RO18547290 RO13548146 SI50223054 SI15012557 HR38192148118 HR69208532837 LV40003521600 LV01010020932 LT119511515 LT100001919017 EE100594102 EE100931558 MT11679112 MT15121333 FR40303265045 FR23334175221 ESB98008204 ES54362315K ESX2482300W ESA58818501 GB980780684 GB304787688 GB684760944 BG175074752 BG7523169263; do
    RC="$(printf '%s\n' "$AUS" | awk -v n="$N" '$1==n {print $2}')"
    [ "$RC" = "0" ] || FEHL="$FEHL $N=$RC"
  done
  if [ -z "$FEHL" ]; then
    ok "#3071: alle 55 gueltigen USt-IdNr werden angenommen (25 Laender)"
  else
    nok "#3071: gueltige Nummern abgewiesen:$FEHL"
  fi
  # --- Seite 2: jede verfaelschte Nummer muss abgewiesen werden. Ohne diese
  # Haelfte waere der Test auch von einer Funktion erfuellt, die immer 0 sagt
  # -- und genau die war der Defekt.
  FEHL=""
  for N in DE136695977 DE813495426 DE111111126 ATU13585628 ATU10223007 NL002455799B12 SE123456789702 SE556194779802 CZ25123892 CZ7103192746 CZ640903927 CZ46505335 SK2022749610 SK2020269114 LU15027443 LU10000357 FI20774741 FI09853609 DK13585629 DK25313764 GR094259217 GR023456781 HU12892313 HU21376415 RO18547291 RO13548147 SI50223055 SI15012558 HR38192148119 HR69208532838 LV40003521601 LV01010020933 LT119511516 LT100001919018 EE100594103 EE100931559 MT11679113 MT15121334 FR40303265046 FR23334175222 ESB98008205 ESA58818502 GB980780685 GB123456789 BG175074753; do
    RC="$(printf '%s\n' "$AUS" | awk -v n="$N" '$1==n {print $2}')"
    [ "$RC" != "0" ] || FEHL="$FEHL $N"
  done
  if [ -z "$FEHL" ]; then
    ok "#3071: alle 45 verfaelschten Nummern werden abgewiesen"
  else
    nok "#3071: verfaelschte Nummern als gueltig angenommen:$FEHL"
  fi
  # --- Die Nummer aus dem Issue, einzeln benannt
  RC1="$(printf '%s\n' "$AUS" | awk '$1=="DE136695976" {print $2}')"
  RC2="$(printf '%s\n' "$AUS" | awk '$1=="DE136695977" {print $2}')"
  if [ "$RC1" = "0" ] && [ "$RC2" != "0" ]; then
    ok "#3071: DE136695976 gueltig, DE136695977 abgewiesen (rc $RC2)"
  else
    nok "#3071: DE136695976=$RC1 DE136695977=$RC2 -- erwartet 0 und ungleich 0"
  fi
fi

cat > "$TMP/luhn.lyx" <<'EOF'
unit main;
import std.io;
import std.validate.luhn;
fn main(): int64 {
  PrintStr("v1 "c);  PrintInt(LuhnValidate("79927398713"c)); PrintStr("\n"c);
  PrintStr("v2 "c);  PrintInt(LuhnValidate("79927398714"c)); PrintStr("\n"c);
  PrintStr("v3 "c);  PrintInt(LuhnValidate("4532015112830366"c)); PrintStr("\n"c);
  PrintStr("v4 "c);  PrintInt(LuhnValidate("45320151128303x6"c)); PrintStr("\n"c);
  PrintStr("v5 "c);  PrintInt(LuhnValidate("4"c)); PrintStr("\n"c);
  PrintStr("cd1 "c); PrintInt(LuhnCheckDigit("7992739871"c)); PrintStr("\n"c);
  PrintStr("cd2 "c); PrintInt(LuhnCheckDigit("453201511283036"c)); PrintStr("\n"c);
  PrintStr("cc1 "c); PrintInt(CreditCardValidate("4532015112830366"c)); PrintStr("\n"c);
  PrintStr("cc2 "c); PrintInt(CreditCardValidate("4532015112830367"c)); PrintStr("\n"c);
  PrintStr("im1 "c); PrintInt(IMEIValidate("352099001761481"c)); PrintStr("\n"c);
  PrintStr("im2 "c); PrintInt(IMEIValidate("352099001761482"c)); PrintStr("\n"c);
  PrintStr("tx1 "c); PrintInt(GermanTaxIDValidate("86095742719"c as int64)); PrintStr("\n"c);
  PrintStr("tx2 "c); PrintInt(GermanTaxIDValidate("47036892816"c as int64)); PrintStr("\n"c);
  PrintStr("tx3 "c); PrintInt(GermanTaxIDValidate("65929970489"c as int64)); PrintStr("\n"c);
  PrintStr("tx4 "c); PrintInt(GermanTaxIDValidate("57549285017"c as int64)); PrintStr("\n"c);
  PrintStr("tx5 "c); PrintInt(GermanTaxIDValidate("86095742718"c as int64)); PrintStr("\n"c);
  PrintStr("tx6 "c); PrintInt(GermanTaxIDValidate("12345678903"c as int64)); PrintStr("\n"c);
  PrintStr("tx7 "c); PrintInt(GermanTaxIDValidate("06095742719"c as int64)); PrintStr("\n"c);
  PrintStr("tx8 "c); PrintInt(GermanTaxIDValidate("8609574271"c as int64)); PrintStr("\n"c);
  return 0;
}
EOF

if uebersetze "$TMP/luhn.lyx" "$TMP/luhn"; then
  AUS="$("$TMP/luhn" 2>&1)"
  w() { printf '%s\n' "$AUS" | awk -v k="$1" '$1==k {print $2}'; }

  if [ "$(w v1)" = "0" ] && [ "$(w v3)" = "0" ]; then
    ok "#3070: gueltige Luhn-Nummern liefern 0 (Konvention wie die uebrigen 24 Units)"
  else
    nok "#3070: v1=$(w v1) v3=$(w v3) -- erwartet 0; die Rueckgabe ist invertiert"
  fi
  if [ "$(w v2)" = "3" ]; then
    ok "#3070: falsche Pruefsumme meldet 3, nicht 0"
  else
    nok "#3070: v2=$(w v2) -- erwartet 3"
  fi
  if [ "$(w v4)" = "2" ] && [ "$(w v5)" = "1" ]; then
    ok "#3070: unbrauchbare Eingabe ist von 'Pruefsumme falsch' unterscheidbar (2 bzw. 1)"
  else
    nok "#3070: Buchstabe=$(w v4) zu kurz=$(w v5) -- erwartet 2 und 1"
  fi
  if [ "$(w cd1)" = "3" ] && [ "$(w cd2)" = "6" ]; then
    ok "#3070: LuhnCheckDigit liefert 3 bzw. 6 (von Hand und gegen python-stdnum nachgerechnet)"
  else
    nok "#3070: LuhnCheckDigit 7992739871=$(w cd1) 453201511283036=$(w cd2) -- erwartet 3 und 6"
  fi
  if [ "$(w cc1)" = "0" ] && [ "$(w cc2)" != "0" ] && [ "$(w im1)" = "0" ] && [ "$(w im2)" != "0" ]; then
    ok "#3070: CreditCardValidate und IMEIValidate folgen derselben Konvention, beidseitig"
  else
    nok "#3070: cc1=$(w cc1) cc2=$(w cc2) im1=$(w im1) im2=$(w im2)"
  fi

  # Beide Seiten in EINER Pruefung: die alte Fassung lieferte fuer jede Nummer
  # 0, und weil 0 dort "ungueltig" hiess, waere eine Pruefung, die nur die
  # gueltigen Nummern ansieht, am alten Stand zufaellig gruen gewesen.
  if [ "$(w tx1)" = "0" ] && [ "$(w tx2)" = "0" ] && [ "$(w tx3)" = "0" ] &&
     [ "$(w tx4)" = "0" ] && [ "$(w tx5)" = "3" ]; then
    ok "#3092: vier gueltige Steuer-IdNr angenommen, die verfaelschte mit 3 abgewiesen"
  else
    nok "#3092: tx1=$(w tx1) tx2=$(w tx2) tx3=$(w tx3) tx4=$(w tx4) tx5=$(w tx5) -- erwartet 0,0,0,0,3"
  fi
  if [ "$(w tx6)" = "5" ] && [ "$(w tx7)" = "5" ] && [ "$(w tx8)" = "1" ]; then
    ok "#3092: Wiederholungsregel, fuehrende Null und Laenge melden je einen eigenen Code"
  else
    nok "#3092: ohne Wiederholung=$(w tx6) fuehrende Null=$(w tx7) zu kurz=$(w tx8) -- erwartet 5, 5, 1"
  fi
fi

# ───────────────────────────── #3072: alle Validate-Units gemeinsam
{
  echo 'unit main;'
  echo 'import std.io;'
  for U in $(ls std/validate/*.lyx | sed 's|std/validate/||; s|\.lyx$||'); do
    echo "import std.validate.$U;"
  done
  echo 'fn main(): int64 {'
  echo '  PrintStr("issn "c); PrintInt(ISSNValidate("20493630"c)); PrintStr("\n"c);'
  echo '  PrintStr("issn2 "c); PrintInt(ISSNValidate("2049-3630"c)); PrintStr("\n"c);'
  echo '  PrintStr("issn3 "c); PrintInt(ISSNValidate("20493631"c)); PrintStr("\n"c);'
  echo '  PrintStr("isbn "c); PrintInt(ISBN13ValidateFull("9783127323207"c)); PrintStr("\n"c);'
  echo '  PrintStr("typ "c); PrintInt(ISBNDetectType("20493630"c)); PrintStr("\n"c);'
  echo '  return 0;'
  echo '}'
} > "$TMP/alle.lyx"

ANZ=$(ls std/validate/*.lyx | wc -l)
if uebersetze "$TMP/alle.lyx" "$TMP/alle"; then
  ok "#3072: alle $ANZ Units in std/validate/ lassen sich gemeinsam importieren"
  AUS="$("$TMP/alle" 2>&1)"
  w2() { printf '%s\n' "$AUS" | awk -v k="$1" '$1==k {print $2}'; }
  if [ "$(w2 issn)" = "0" ] && [ "$(w2 issn2)" = "0" ] && [ "$(w2 issn3)" = "3" ]; then
    ok "#3072: ISSNValidate liefert dieselben Werte wie vorher (0, 0, 3)"
  else
    nok "#3072: issn=$(w2 issn) issn2=$(w2 issn2) issn3=$(w2 issn3) -- erwartet 0, 0, 3"
  fi
  if [ "$(w2 isbn)" = "0" ] && [ "$(w2 typ)" = "8" ]; then
    ok "#3072: ISBN13ValidateFull und ISBNDetectType bleiben unberuehrt"
  else
    nok "#3072: isbn=$(w2 isbn) typ=$(w2 typ) -- erwartet 0 und 8"
  fi
fi

# #4054: die Rechenbeispiele der Normgeber selbst, je mit einer falschen Ziffer.
# PZN: IFA 2024-01-26; KVNR: Richtlinie § 290 SGB V Anlage 1; VIN: 49 CFR 565.15 Table VI.
cat > "$TMP/norm.lyx" <<'EOF'
unit main;
import std.io;
import std.validate.de_numbers;
import std.validate.de_personal;
import std.validate.vin;
fn p(v: int64) { PrintInt(v); PrintStr(" "c); }
fn main(): int64 {
  p(DEPZNValidate("27580899"c as int64)); p(DEPZNValidate("27580898"c as int64));
  p(DEGKVValidate("A000500015"c as int64)); p(DEGKVValidate("C000500021"c as int64)); p(DEGKVValidate("A000500016"c as int64));
  p(VINValidate("1G4AH59H45G118341"c as int64)); p(VINValidate("1G4AH59H55G118341"c as int64));
  return 0;
}
EOF
if uebersetze "$TMP/norm.lyx" "$TMP/norm"; then
  AUS="$("$TMP/norm" 2>&1)"
  [ "$AUS" = "0 3 0 0 3 0 3 " ] && ok "#4054: PZN/KVNR/VIN-Beispiele der Normgeber" || nok "#4054: '$AUS' -- erwartet '0 3 0 0 3 0 3 '"
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
