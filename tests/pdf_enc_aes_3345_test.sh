#!/usr/bin/env bash
# tests/pdf_enc_aes_3345_test.sh — PdfSetEncryption stuft nie still zu RC4-128 herab (#3345);
# AES128/AES256 sind seit #3364 umgesetzt.
#
# Beide Seiten: RC4-128, AES128 und AES256 werden ANGENOMMEN (Rueckgabe 0, Typ 1/2/3;
# AES seit #3364 umgesetzt), NONE ebenso (Typ 0); ein unbekannter Wert wird ABGEWIESEN
# (-1) und laesst den zuletzt gesetzten Typ unveraendert -- nie still RC4. Die Typwerte stehen im Erzeugnis
# (peek64 auf PDF_DOC_ENCTYPE), nicht nur in der Rueckgabe.
# Vor dem Fix war die Funktion void und setzte AES256 auf RC4 (Typ 1): der Test
# war rot (Uebersetzungsfehler bei der Rueckgabe, sonst Typ 1 statt 0).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/p.lyx" <<'EOF'
import std.io;
import std.pdf;
fn main(): int64 {
  var doc: int64 := PdfNew();
  var r: int64 := 0;
  PrintLn(peek64(doc + PDF_DOC_ENCTYPE));
  r := PdfSetEncryption(doc, PDF_ENC_AES256);
  PrintLn(r);
  PrintLn(peek64(doc + PDF_DOC_ENCTYPE));
  r := PdfSetEncryption(doc, PDF_ENC_RC4_128);
  PrintLn(r);
  PrintLn(peek64(doc + PDF_DOC_ENCTYPE));
  r := PdfSetEncryption(doc, PDF_ENC_AES128);
  PrintLn(r);
  PrintLn(peek64(doc + PDF_DOC_ENCTYPE));
  r := PdfSetEncryption(doc, 7);
  PrintLn(r);
  PrintLn(peek64(doc + PDF_DOC_ENCTYPE));
  r := PdfSetEncryption(doc, PDF_ENC_NONE);
  PrintLn(r);
  PrintLn(peek64(doc + PDF_DOC_ENCTYPE));
  return 0;
}
EOF

if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/p") >"$TMP/p.log" 2>&1; then
  ulimit -v 4000000
  timeout 20 "$TMP/p" > "$TMP/out" 2>&1
  zeile() { sed -n "$1p" "$TMP/out"; }
  [ "$(zeile 1)" = 0 ] && ok "Ausgangstyp NONE (0)" || no "Ausgangstyp" "erhalten '$(zeile 1)'"
  [ "$(zeile 2)" = 0 ] && ok "AES256: Rueckgabe 0 (#3364)" || no "AES256 Rueckgabe" "erhalten '$(zeile 2)'"
  [ "$(zeile 3)" = 3 ] && ok "AES256: Typ 3" || no "AES256 Typ" "erhalten '$(zeile 3)'"
  [ "$(zeile 4)" = 0 ] && ok "RC4-128: Rueckgabe 0" || no "RC4 Rueckgabe" "erhalten '$(zeile 4)'"
  [ "$(zeile 5)" = 1 ] && ok "RC4-128: Typ 1" || no "RC4 Typ" "erhalten '$(zeile 5)'"
  [ "$(zeile 6)" = 0 ] && ok "AES128: Rueckgabe 0 (#3364)" || no "AES128 Rueckgabe" "erhalten '$(zeile 6)'"
  [ "$(zeile 7)" = 2 ] && ok "AES128: Typ 2" || no "AES128 Typ" "erhalten '$(zeile 7)'"
  [ "$(zeile 8)" = -1 ] && ok "unbekannter Typ 7: Rueckgabe -1" || no "Typ 7 Rueckgabe" "erhalten '$(zeile 8)'"
  [ "$(zeile 9)" = 2 ] && ok "unbekannter Typ 7: Typ bleibt 2 (nicht still RC4)" || no "Typ 7 Typ" "erhalten '$(zeile 9)'"
  [ "$(zeile 10)" = 0 ] && ok "NONE: Rueckgabe 0" || no "NONE Rueckgabe" "erhalten '$(zeile 10)'"
  [ "$(zeile 11)" = 0 ] && ok "NONE: Typ 0" || no "NONE Typ" "erhalten '$(zeile 11)'"
else
  no "Uebersetzung" "$(grep -i error "$TMP/p.log" | head -1)"
fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
