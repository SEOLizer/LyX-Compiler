#!/usr/bin/env bash
# #3131/#3187 SVG-Animationen, #3118 MP3Parse, #3060 PDF-Verschluesselung.
. "$(dirname "$0")/lib/s1_kopf.sh"

cat > "$TMP/svg.lyx" <<'L'
unit svg;
import std.svg;
fn bild(nachher: int64, motion: int64): void {
  var d: int64 := SvgNew(400.0, 300.0);
  SvgSetPrettyPrint(d, 1);
  SvgSetFill(d, 1.0, 0.0, 0.0);
  SvgCircle(d, 200.0, 220.0, 40.0);
  if (nachher == 1) { SvgApply(d); }
  if (motion == 1) { SvgAnimateMotion(d, SVG_ELEM_CIRCLE, "M 0 0 L 10 10"c, 2.0, 1); }
  else { SvgAnimate(d, SVG_ELEM_CIRCLE, "fill"c, "red"c, "blue"c, 2.0); }
  if (nachher == 0) { SvgApply(d); }
  SvgSave(d, PFAD(nachher * 2 + motion));
}
fn PFAD(n: int64): pchar {
  if (n == 0) { return "a0.svg"c; }
  if (n == 1) { return "a1.svg"c; }
  if (n == 2) { return "a2.svg"c; }
  return "a3.svg"c;
}
fn main(): int64 {
  bild(0, 0); bild(0, 1); bild(1, 0); bild(1, 1);
  return 0;
}
L
if baue svg; then
  lauf svg
  cat > "$TMP/xml.py" <<'P'
import sys, xml.dom.minidom as m
try: d = m.parse(sys.argv[1])
except Exception as e: sys.exit("kein XML: %s" % e)
a = [n for n in d.getElementsByTagName("*") if n.tagName.startswith("animate")]
if len(a) != 1: sys.exit("%d Animationen" % len(a))
if a[0].parentNode.tagName == "circle": sys.exit(0)
if a[0].parentNode.tagName != "svg": sys.exit("Eltern: " + a[0].parentNode.tagName)
P
  for i in 0 1 2 3; do
    out=$(python3 -I "$TMP/xml.py" "$TMP/a$i.svg" 2>&1) && ok "SVG a$i: wohlgeformt, Animation vorhanden" \
      || nok "SVG a$i: $out"
  done
  # #3187: die nach dem Element geschriebene Animation ist eingerueckt.
  for i in 0 2; do
    grep -q '^  <animate' "$TMP/a$i.svg" && ok "SVG a$i: Einrueckung" || nok "SVG a$i: Einrueckung"
  done
fi

python3 -I - "$TMP" <<'P'
import sys, struct
t = sys.argv[1]
def datei(n, kopf, laenge, xing=None):
    b = bytearray(laenge); b[0:4] = bytes(kopf)
    if xing: b[36:48] = b"Xing" + struct.pack(">II", 1, xing)
    open(t + "/" + n, "wb").write(b)
datei("l2.mp3",   [0xFF,0xFD,0xA0,0x00], 48000)          # MPEG-1 II  192k
datei("xing.mp3", [0xFF,0xFB,0x90,0x00], 40000, 1000)    # MPEG-1 III, 1000 Frames
datei("cbr.mp3",  [0xFF,0xFB,0x90,0x00], 80000)          # MPEG-1 III 128k
datei("m2.mp3",   [0xFF,0xF5,0x80,0x00], 16000)          # MPEG-2 II   64k
P
cat > "$TMP/mp3.lyx" <<'L'
unit mp3;
import std.audio;
fn m(n: pchar, p: pchar) {
  var i: AudioInfo;
  var rc: int64 := MP3Parse(p, i);
  PrintStr(n); PrintStr("="c);
  PrintStr(IntToStr(rc)); PrintStr(" "c);
  PrintStr(IntToStr(i.sampleRate)); PrintStr(" "c);
  PrintLn(IntToStr(i.durationMs));
}
fn main(): int64 {
  m("l2"c, "l2.mp3"c); m("xing"c, "xing.mp3"c); m("cbr"c, "cbr.mp3"c); m("m2"c, "m2.mp3"c);
  return 0;
}
L
if baue mp3; then
  lauf mp3
  soll mp3 "l2=0 44100 2000"    "Layer II rechnet mit seiner Tabelle"
  soll mp3 "xing=0 44100 26122" "Dauer aus dem Xing-Kopf"
  soll mp3 "cbr=0 44100 5000"   "Dauer einer Datei ueber 32 KiB"
  soll mp3 "m2=0 22050 2000"    "MPEG-2 Layer II"
fi

cat > "$TMP/pdf.lyx" <<'L'
unit pdf;
import std.pdf;
fn schreibe(pfad: pchar): int64 {
  var doc: int64 := PdfNew();
  var page: int64 := PdfAddPage(doc, PDF_A4_W, PDF_A4_H);
  PdfSetFont(doc, page, PDF_FONT_HELVETICA, 14.0);
  PdfTextAt(doc, page, 72.0, 750.0, "Geheimtext");
  PdfSetEncryption(doc, PDF_ENC_RC4_128);
  PdfSetUserPassword(doc, "nutzer");
  PdfSetOwnerPassword(doc, "eigner");
  var rc: int64 := PdfSave(doc, pfad);
  PdfFree(doc);
  return rc;
}
fn main(): int64 {
  if (schreibe("a.pdf"c) != 0) { return 1; }
  return schreibe("b.pdf"c);
}
L
if baue pdf; then
  lauf pdf
  cat > "$TMP/pdf.py" <<'P'
import sys, re, hashlib
PAD = bytes.fromhex("28BF4E5E4E758A4164004E56FFFA01082E2E00B6D0683E802F0CA9FE6453697A")
def rc4(k, d):
    s = list(range(256)); j = 0
    for i in range(256):
        j = (j + s[i] + k[i % len(k)]) & 255; s[i], s[j] = s[j], s[i]
    i = j = 0; o = bytearray()
    for c in d:
        i = (i + 1) & 255; j = (j + s[i]) & 255; s[i], s[j] = s[j], s[i]
        o.append(c ^ s[(s[i] + s[j]) & 255])
    return bytes(o)
def lies(p):
    d = open(p, "rb").read()
    feld = lambda r: re.search(r, d).group(1)
    return (bytes.fromhex(feld(rb"/O <([0-9A-F]+)>").decode()),
            bytes.fromhex(feld(rb"/U <([0-9A-F]+)>").decode()),
            int(feld(rb"/P (-?\d+)")),
            bytes.fromhex(feld(rb"/ID \[<([0-9A-F]+)>").decode()))
def passt(pw, O, U, P, ID):
    k = hashlib.md5((pw + PAD)[:32] + O + (P & 0xFFFFFFFF).to_bytes(4, "little") + ID).digest()
    for _ in range(50): k = hashlib.md5(k).digest()
    h = hashlib.md5(PAD + ID).digest()
    for i in range(20): h = rc4(bytes(x ^ i for x in k), h)
    return h == U[:16]
a, b = lies(sys.argv[1]), lies(sys.argv[2])
print("nutzer=%d" % passt(b"nutzer", *a))
print("falsch=%d" % passt(b"falsch", *a))
print("vorzeichen=%d" % (-2**31 <= a[2] < 0))
print("id_nicht_u=%d" % (a[3] != a[1][:16]))
print("id_je_datei=%d" % (a[3] != b[3]))
P
  python3 -I "$TMP/pdf.py" "$TMP/a.pdf" "$TMP/b.pdf" >"$TMP/pdfp.out" 2>&1
  soll pdfp "nutzer=1"      "Nutzerkennwort erfuellt Algorithmus 5"
  soll pdfp "falsch=0"      "falsches Kennwort nicht"
  soll pdfp "vorzeichen=1"  "/P vorzeichenbehaftet"
  soll pdfp "id_nicht_u=1"  "/ID nicht aus /U abgeleitet"
  soll pdfp "id_je_datei=1" "/ID je Datei verschieden"
  # Zusatz, wo vorhanden: ein fremder Leser oeffnet die Datei.
  if command -v pdftotext >/dev/null 2>&1; then
    pdftotext -upw nutzer "$TMP/a.pdf" - 2>/dev/null | grep -q Geheimtext \
      && ok "pdftotext liest mit dem Nutzerkennwort" || nok "pdftotext mit Nutzerkennwort"
    pdftotext -opw eigner "$TMP/a.pdf" - 2>/dev/null | grep -q Geheimtext \
      && ok "pdftotext liest mit dem Eignerkennwort" || nok "pdftotext mit Eignerkennwort"
  fi
fi
ende
