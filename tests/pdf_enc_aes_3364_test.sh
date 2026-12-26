#!/usr/bin/env bash
# tests/pdf_enc_aes_3364_test.sh — #3364: PdfSetEncryption AES128 (V4/R4, AESV2) und
# AES256 (V5/R6, AESV3), geprueft mit poppler (pdftotext/pdfinfo -upw/-opw).
#
# Vorher wies PdfSetEncryption AES mit -1 ab. Gemessen wird die WIRKUNG, nicht
# das Vorhandensein: die Gegenstelle (poppler) entschluesselt Text UND Titel, das
# richtige Kennwort oeffnet, ein falsches nicht, und ohne Kennwort ist nichts
# zu lesen. Beide Seiten: im Erzeugnis steht bei verschluesselten Dateien der
# Klartext nicht (unkomprimiert), bei der Kontrolle ohne Verschluesselung schon.
# Die Kontrolle RC4 laeuft mit, damit ein poppler-Fehler nicht als AES-Fehler gilt.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }
for w in pdftotext pdfinfo python3; do
  command -v $w >/dev/null 2>&1 || { echo "SKIP $w fehlt (poppler-utils/python3)"; echo "--- 0 PASS, 0 FAIL"; exit 0; }
done
"$LYXC" --std-path="$ROOT" "$ROOT/tests/pdf_enc_aes_3364.lyx" -o "$TMP/p" >"$TMP/b.log" 2>&1 || { no "uebersetzen" "$(tail -3 "$TMP/b.log")"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }
gen() { ( ulimit -v 4000000; timeout 60 "$TMP/p" "$@" ) 2>&1; }

# Kontrolle ohne Verschluesselung: der Klartext steht in der Datei (sonst sagt das Fehlen nichts).
gen 0 0 - - - "$TMP/klar.pdf" >/dev/null
[ "$(grep -a -c "GEHEIMTEXT" "$TMP/klar.pdf")" -ge 1 ] && [ "$(grep -a -c "Titel ohne Geheimnis" "$TMP/klar.pdf")" -ge 1 ] \
  && ok "Kontrolle: unverschluesselt steht der Klartext in der Datei" || no "Kontrolle Klartext" ""

for spec in "1:RC4:RC4" "2:AES128:AES" "3:AES256:AES-256"; do
  t="${spec%%:*}"; rest="${spec#*:}"; name="${rest%%:*}"; alg="${rest#*:}"
  for k in 0 1; do
    f="$TMP/$name-$k.pdf"
    out="$(gen $t $k benutzer eigentuemer - "$f")"
    echo "$out" | head -1 | grep -qx 0 && ok "$name k=$k: PdfSetEncryption liefert 0" || no "$name k=$k Rueckgabe" "$out"
    echo "$out" | grep -qx "save=0" || no "$name k=$k speichern" "$out"
    pdfinfo -upw benutzer "$f" 2>&1 | grep -q "algorithm:$alg)" && ok "$name k=$k: poppler meldet Algorithmus $alg" || no "$name k=$k Algorithmus" "$(pdfinfo -upw benutzer "$f" 2>&1 | grep -i 'encrypt\|error')"
    txt="$(pdftotext -upw benutzer "$f" - 2>&1 | tr -d "\f" | tr "\n" "|")"
    [ "$txt" = "GEHEIMTEXT Erste Seite||ZWEITE Seite mit anderem Inhalt||" ] && ok "$name k=$k: Benutzerkennwort -> beide Seiten im Klartext" || no "$name k=$k Text" "$txt"
    pdfinfo -upw benutzer "$f" 2>&1 | grep -q "^Title: *Titel ohne Geheimnis\$" && ok "$name k=$k: Titel (verschluesselte Zeichenkette) lesbar" || no "$name k=$k Titel" "$(pdfinfo -upw benutzer "$f" 2>&1 | grep -i 'title\|error')"
    [ "$(pdftotext -opw eigentuemer "$f" - 2>&1 | head -1)" = "GEHEIMTEXT Erste Seite" ] && ok "$name k=$k: Eigentuemerkennwort oeffnet" || no "$name k=$k Eigentuemer" ""
    pdftotext -upw falsch "$f" - 2>&1 | grep -q "Incorrect password" && ok "$name k=$k: falsches Kennwort abgewiesen" || no "$name k=$k falsches Kennwort" ""
    pdftotext "$f" - 2>&1 | grep -q "Incorrect password" && ok "$name k=$k: ohne Kennwort abgewiesen" || no "$name k=$k ohne Kennwort" ""
  done
  # Erzeugnis: unkomprimiert steht weder Text noch Titel im Klartext.
  f="$TMP/$name-0.pdf"
  [ "$(grep -a -c "GEHEIMTEXT\|Titel ohne Geheimnis\|ZWEITE Seite" "$f")" = 0 ] && ok "$name: kein Klartext im Erzeugnis" || no "$name Klartext im Erzeugnis" ""
done

# Woerterbuch: CFM, V und R stehen so im Erzeugnis.
grep -a -q "/V 4 /R 4 .*/CFM /AESV2 .*/StmF /StdCF /StrF /StdCF" "$TMP/AES128-0.pdf" && ok "AES128: /V 4 /R 4, CFM AESV2, StmF/StrF" || no "AES128 Woerterbuch" "$(grep -a -o '/Filter /Standard[^>]*' "$TMP/AES128-0.pdf" | head -c 300)"
grep -a -q "/V 5 /R 6 .*/CFM /AESV3 .*/OE <.*/UE <.*/Perms <" "$TMP/AES256-0.pdf" && ok "AES256: /V 5 /R 6, CFM AESV3, /OE /UE /Perms" || no "AES256 Woerterbuch" ""
head -c 8 "$TMP/AES256-0.pdf" | grep -q "%PDF-1.7" && head -c 8 "$TMP/AES128-0.pdf" | grep -q "%PDF-1.6" && ok "Kopfversion: AES128 1.6, AES256 1.7" || no "Kopfversion" "$(head -c 8 "$TMP/AES256-0.pdf")"

# Nur Eigentuemerkennwort (leeres Benutzerkennwort) + Berechtigungen: oeffnet ohne Kennwort, Rechte gelten.
for t in 2 3; do
  f="$TMP/perm$t.pdf"; gen $t 0 - eigentuemer 1 "$f" >/dev/null
  info="$(pdfinfo "$f" 2>&1)"
  echo "$info" | grep -q "print:yes copy:no change:no" && ok "typ $t: leeres Benutzerkennwort oeffnet, Rechte print:yes copy:no change:no" || no "typ $t Rechte" "$(echo "$info" | grep -i 'encrypt\|error')"
  [ "$(pdftotext "$f" - 2>&1 | head -1)" = "GEHEIMTEXT Erste Seite" ] || no "typ $t ohne Kennwort" ""
done

# Zufalls-IV: zwei Seiten mit GLEICHEM Inhalt ergeben verschiedene Strombytes (AESV3 nimmt fuer
# beide denselben Schluessel; ein fester IV gaebe gleiche Chiffrate).
for t in 2 3; do
  f="$TMP/gleich$t.pdf"; gen $t 0 benutzer eigentuemer - "$f" gleich >/dev/null
  python3 -I - "$f" <<'PY' && ok "typ $t: gleicher Inhalt -> verschiedene Chiffrate (Zufalls-IV)" || no "typ $t IV" "gleiche Chiffrate"
import re, sys
d = open(sys.argv[1], "rb").read()
s = [m.group(1) for m in re.finditer(rb"stream\n(.*?)endstream", d, re.S)]
s = [x for x in s if len(x) >= 32]
sys.exit(0 if len(s) >= 2 and len(set(s)) == len(s) and len({len(x) for x in s}) == 1 else 1)
PY
done
# #4053: faellt der Zufall aus (strace injiziert EIO in getrandom), schreibt PdfSave
# nichts und meldet -7. Vorher: AES256 schrieb den Klartext mit Rueckgabe 0.
if command -v strace >/dev/null 2>&1 && strace -e trace=getrandom -o /dev/null true 2>/dev/null; then
  for t in 2 3; do
    f="$TMP/eio$t.pdf"
    out="$(strace -f -o /dev/null -e inject=getrandom:error=EIO "$TMP/p" $t 0 benutzer eigentuemer - "$f" 2>&1)"
    echo "$out" | grep -qx "save=-7" && [ ! -e "$f" ] && ok "typ $t: Zufall faellt aus -> -7, keine Datei" || no "typ $t ohne Zufall" "$out"
  done
else
  echo "SKIP strace fehlt: Fehlerweg ohne Zufall nicht gemessen"
fi

echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
