#!/usr/bin/env bash
# tests/pdf_enc_vollstaendig_3377_test.sh — #3377: bei PdfSetEncryption bleibt KEIN Strom und KEINE
# Zeichenkette im Klartext (vorher: Bilder, Fonts, ToUnicode, XObjects, Formular-Erscheinungen, Anhaenge,
# XMP sowie die Zeichenketten in Annotationen, Gliederung, Formularfeldern, Namensbaeumen, Ebenen,
# Seitenmarken und /CIDSystemInfo). Gemessen wird am ERZEUGNIS: der Pruefer
# (pdf_enc_vollstaendig_3377_pruefer.py, ohne poppler) entschluesselt jeden Strom und jede Zeichenkette
# mit dem Benutzerkennwort und verlangt die Marken; ohne den Fix steht FEHLT/KLARTEXT da.
# Dazu R6: Kennwort ueber 32 Byte (bis 127) und /Extensions (ADBE, Stufe 8) im Katalog.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }
FONT=""
for f in /usr/share/fonts/truetype/dejavu/DejaVuSans.ttf /usr/share/fonts/truetype/lato/Lato-Medium.ttf /usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf; do [ -f "$f" ] && { FONT="$f"; break; }; done
for w in python3 pdftotext; do
  command -v $w >/dev/null 2>&1 || { echo "SKIP $w fehlt"; echo "--- 0 PASS, 0 FAIL"; exit 0; }
done
python3 -I -c "import cryptography" 2>/dev/null || { echo "SKIP python3-cryptography fehlt"; echo "--- 0 PASS, 0 FAIL"; exit 0; }
[ -n "$FONT" ] || { echo "SKIP keine TrueType-Schrift am Host"; echo "--- 0 PASS, 0 FAIL"; exit 0; }
"$LYXC" --std-path="$ROOT" "$ROOT/tests/pdf_enc_vollstaendig_3377.lyx" -o "$TMP/p" >"$TMP/b.log" 2>&1 || { no "uebersetzen" "$(tail -3 "$TMP/b.log")"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }
gen() { ( ulimit -v 4000000; timeout 60 "$TMP/p" "$@" ) 2>&1; }
PR="$ROOT/tests/pdf_enc_vollstaendig_3377_pruefer.py"
MARKEN="XQMARKE XQZIEL XQANHANG.txt XQEBENE XQGLIEDERUNG XQNOTIZTITEL XQNOTIZTEXT http://xqlink.example/ XQFELDNAME XQFELDWERT XQCHECK XQRADIOGRUPPE XQCOMBO XQCOMBOITEM XQTITEL XQAUTOR Adobe Identity"
LANG40="dieses-kennwort-ist-laenger-als-32-byte-0123456789"

# Kontrolle: unverschluesselt steht der Klartext in der Datei (sonst sagt sein Fehlen nichts).
gen 0 - - "$FONT" "$TMP/klar.pdf" >/dev/null
[ "$(grep -a -c "XQANHANGINHALT" "$TMP/klar.pdf")" -ge 1 ] && [ "$(grep -a -c "(XQFELDNAME)" "$TMP/klar.pdf")" -ge 1 ] \
  && ok "Kontrolle: unverschluesselt steht Anhang und Feldname im Klartext" || no "Kontrolle Klartext"

for spec in "1:rc4:RC4" "2:aes128:AES128" "3:aes256:AES256"; do
  t="${spec%%:*}"; r="${spec#*:}"; alg="${r%%:*}"; name="${r#*:}"
  f="$TMP/$name.pdf"
  out="$(gen $t benutzer eigen "$FONT" "$f")"
  echo "$out" | grep -qx "save=0" || no "$name speichern" "$out"
  res="$(python3 -I "$PR" "$f" benutzer "$alg" $MARKEN 2>&1)"; rc=$?
  [ $rc -eq 0 ] && ok "$name: jeder Strom und jede Zeichenkette entschluesselt, alle Marken da ($(echo "$res" | grep -c '^OK') Pruefungen)" || no "$name Pruefer" "$(echo "$res" | grep -v '^OK' | head -8)"
  # Beide Seiten: im Erzeugnis steht keine Marke im Klartext (RC4/AES: Bytefolgen zufaellig, Marken lang genug).
  # Exakt die bekannten Marken suchen: ein Muster wie XQ[A-Z]{4,} trifft gelegentlich Chiffratbytes.
  rest="$(grep -a -o -F "$(printf '%s\n' $MARKEN XQANHANGINHALT XQTEXT | grep -i xq)" "$f" | sort -u | tr '\n' ' ')"
  [ -z "$rest" ] && ok "$name: keine Marke im Klartext der Datei (ausser dem Namen /XQRADIOWERT)" || no "$name Klartext" "$rest"
  [ "$(pdftotext -upw benutzer "$f" - 2>&1 | head -1)" = "XQTEXT Seite" ] && ok "$name: poppler liest den Seitentext" || no "$name poppler"
done

# R6: /Extensions (Adobe Stufe 8) nur bei AES-256.
grep -a -q "/Extensions << /ADBE << /BaseVersion /1.7 /ExtensionLevel 8 >> >>" "$TMP/AES256.pdf" && ok "AES256: /Extensions ADBE Stufe 8 im Katalog" || no "AES256 Extensions"
! grep -a -q "/Extensions" "$TMP/AES128.pdf" && ! grep -a -q "/Extensions" "$TMP/RC4.pdf" && ok "AES128/RC4: kein /Extensions" || no "Extensions bei R3/R4"

# R6 mit Kennwort ueber 32 Byte (erlaubt bis 127): das ganze Kennwort gilt, ein auf 32 Byte gekuerztes nicht.
f="$TMP/lang.pdf"; gen 3 "$LANG40" "$LANG40" "$FONT" "$f" >/dev/null
python3 -I "$PR" "$f" "$LANG40" aes256 XQTITEL >/dev/null 2>&1 && ok "AES256: 40-Byte-Kennwort oeffnet im Pruefer (Hash ueber alle 40 Byte)" || no "40-Byte-Kennwort Pruefer"
# poppler kennt Kennwoerter nur bis 32 Byte (feste Puffer in pdftotext/pdfinfo) -> unabhaengige Gegenstelle ist ghostscript.
if command -v gs >/dev/null 2>&1; then
  gsl() { gs -q -dNOPAUSE -dBATCH -sDEVICE=txtwrite -sOutputFile=- -sPDFPassword="$1" "$f" 2>&1; }
  gsl "$LANG40" | grep -q "XQTEXT Seite" && ok "AES256: ghostscript oeffnet mit dem vollen 40-Byte-Kennwort" || no "40-Byte ghostscript"
  gsl "${LANG40:0:32}" | grep -q "Password did not work" && ok "AES256: das auf 32 Byte gekuerzte Kennwort wird abgewiesen" || no "32-Byte-Praefix wird akzeptiert"
else echo "SKIP ghostscript fehlt (40-Byte-Kennwort nur im Pruefer gemessen)"; fi
echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
