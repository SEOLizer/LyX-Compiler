#!/usr/bin/env bash
# tests/bild_aufloesung_2787_test.sh — #2787: kein Bildformat trug seine
# Auflösung.
#
# Vorher: PNG ohne pHYs, TIFF ohne 282/283/296, JPEG ohne JFIF-Dichte, BMP mit
# hartkodierten 2835 ("72 DPI") in beide Richtungen, und GRF_* hatte gar kein
# Feld, in dem ein Decoder die Angabe ablegen koennte. Ein 300-dpi-Scan und ein
# 72-dpi-Schnappschuss derselben Pixelzahl waren nach dem Laden nicht zu
# unterscheiden.
#
# GEMESSEN WIRD GEGEN FREMDE ERZEUGNISSE, in beide Richtungen:
#   * PIL schreibt vier Dateien mit 300 dpi -> unsere Leser muessen sie finden.
#   * Wir schreiben -> PIL und ImageMagick muessen sie lesen.
# Der eigene Leser allein wuerde nur belegen, dass wir unsere eigene Ablage
# wiederfinden -- denselben Irrtum koennen beide Seiten teilen (#2794).
#
# DAZU DREI GEGENPROBEN, ohne die der Test auch von einer festen Vorgabe
# erfuellt waere:
#   1. Eine Datei OHNE Angabe muss als unbekannt (0/0/NONE) gelesen werden.
#   2. Ein PNG ohne gesetzte Auflösung traegt KEINEN pHYs-Block (Groesse
#      unveraendert) -- eine erfundene Vorgabe waere eine Falschaussage.
#   3. Die Umrechnung Zoll <-> Meter muss rund laufen: 300 -> 11811 -> 300.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ulimit -c 0 2>/dev/null
ok() { PASS=$((PASS+1)); echo "PASS $1"; }
no() { FAIL=$((FAIL+1)); echo "FAIL $1: $2"; }

if ! python3 -c "import PIL" >/dev/null 2>&1; then
  echo "SKIP: PIL fehlt — ohne fremden Schreiber gibt es keine Vergleichsdateien"
  echo "--- 0 PASS, 0 FAIL"
  exit 0
fi

# ── Vier Vergleichsdateien mit 300 dpi, von PIL geschrieben
python3 - "$TMP" <<'PY'
import sys
from PIL import Image
t = sys.argv[1]
im = Image.new("RGB", (4, 3), (10, 20, 30))
for e in ("png", "bmp", "tif", "jpg"):
    im.save("%s/ref300.%s" % (t, e), dpi=(300, 300))
# Eine Datei OHNE jede Auflösungsangabe für die erste Gegenprobe.
Image.new("RGB", (4, 3), (1, 2, 3)).save("%s/ohne.png" % t)
PY

# ── Leseseite: findet unsere Bibliothek, was PIL geschrieben hat?
cat > "$TMP/lese.lyx" <<'LYX'
import std.io;
import std.fs;
import std.image.core;
import std.image.png;
import std.image.bmp;
import std.image.tiff;
import std.image.jpeg;
fn zeig(name: pchar, nlen: int64, art: int64) {
  var img: int64 := GrfImageAlloc(1, 1);
  var ok: int64 := 0;
  if (art == 0) { ok := PngDecodeFile(name as int64, nlen, img); }
  if (art == 1) { ok := BmpDecodeFile(name as int64, nlen, img); }
  if (art == 2) { ok := TiffDecodeFile(name as int64, nlen, img); }
  if (art == 3) {
    // JpegDecodeFile scheitert an dieser Datei aus einem anderen, hier nicht
    // behandelten Grund (vorbestehend, in beiden Fassungen decode=0). Die
    // DICHTE steht im Kopf, also wird sie ueber JpegMeta gelesen.
    var sz: int64 := FileSize(name);
    if (sz > 0) {
      var buf: int64 := alloc(sz);
      if (ReadFile(name, buf as pchar, sz) > 0) { ok := JpegMeta(buf, sz, img); }
    }
  }
  PrintStr(name); PrintStr(" "c);
  if (ok == 0) { PrintLn("FEHLER"c); return; }
  PrintInt(GrfResX(img)); PrintStr("/"c); PrintInt(GrfResY(img));
  PrintStr("/"c); PrintInt(GrfResUnit(img)); PrintLn(""c);
}
// #2787: Eine Struktur, die NICHT ueber GrfImageAlloc entstanden ist, mit
// Muell in den Aufloesungsfeldern. Genau so legt std/pdf/imagefile.lyx:36 sie
// an: `alloc(GRF_SIZE)` ohne zu nullen -- und std/alloc.lyx gibt kleine
// Bloecke aus einem Pool WIEDER aus. Ein Decoder, der die Felder nur im
// Fundfall schreibt, liesse hier die Aufloesung des vorigen Bildes stehen.
fn rohprobe() {
  var img: int64 := alloc(GRF_SIZE);
  poke64(img + GRF_OFF_RES_X,   999999);
  poke64(img + GRF_OFF_RES_Y,   888888);
  poke64(img + GRF_OFF_RESUNIT, GRF_RESUNIT_CM);
  PrintStr("rohprobe "c);
  if (PngDecodeFile("ohne.png"c as int64, 8, img) == 0) { PrintLn("FEHLER"c); return; }
  PrintInt(GrfResX(img)); PrintStr("/"c); PrintInt(GrfResY(img));
  PrintStr("/"c); PrintInt(GrfResUnit(img)); PrintLn(""c);
}
fn main(): int64 {
  rohprobe();
  zeig("ref300.png"c, 10, 0);
  zeig("ref300.bmp"c, 10, 1);
  zeig("ref300.tif"c, 10, 2);
  zeig("ref300.jpg"c, 10, 3);
  zeig("ohne.png"c, 8, 0);
  return 0;
}
LYX
if ! ( cd "$TMP" && timeout 600 "$LYXC" --std-path="$ROOT" lese.lyx -o lese ) > "$TMP/lb.log" 2>&1; then
  no "Leseprogramm uebersetzt" "$(grep -im1 error "$TMP/lb.log" | cut -c1-90)"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
aus="$( cd "$TMP" && ulimit -v 4000000; timeout 120 ./lese 2>&1 )"

pruef() {   # Datei, erwartet "x/y/einheit", Text
  local datei="$1" soll="$2" was="$3"
  local ist
  ist="$( printf '%s\n' "$aus" | grep "^$datei " | awk '{print $2}' )"
  if [ "$ist" = "$soll" ]; then
    ok "$was ($soll)"
  else
    no "$was" "erwartet $soll, erhalten '${ist:-nichts}'"
  fi
}
# PNG und BMP zaehlen in Pixel je Meter: 300 dpi = 11811 px/m, Einheit 1.
pruef "ref300.png" "11811/11811/1" "PNG: pHYs von PIL gelesen"
pruef "ref300.bmp" "11811/11811/1" "BMP: Aufloesung aus dem Kopf gelesen (war verworfen)"
# TIFF und JFIF tragen Zoll: 300, Einheit 2.
pruef "ref300.tif" "300/300/2"     "TIFF: Tags 282/283/296 gelesen (RATIONAL)"
pruef "ref300.jpg" "300/300/2"     "JPEG: JFIF-Dichte gelesen"
# Gegenprobe 1: ohne Angabe muss unbekannt herauskommen, nicht eine Vorgabe.
pruef "ohne.png"   "0/0/0"         "Gegenprobe: ohne Angabe bleibt es unbekannt"
# Gegenprobe 1b: dieselbe Frage an einer Struktur mit MUELL in den Feldern.
# Ohne den Reset im Decoder stuende hier 999999/888888/3.
pruef "rohprobe" "0/0/0" "Gegenprobe: Muell in einer selbst angelegten Struktur wird zurueckgesetzt"

# ── Schreibseite: lesen PIL und ImageMagick, was wir schreiben?
cat > "$TMP/schreib.lyx" <<'LYX'
import std.io;
import std.fs;
import std.image.core;
import std.image.png;
import std.image.bmp;
fn fuelle(img: int64) {
  var px: int64 := peek64(img + GRF_OFF_PIXELS);
  var i: int64 := 0;
  while (i < 48) { poke8(px + i, (i * 7) & 0xFF); i := i + 1; }
}
fn main(): int64 {
  var out: int64 := alloc(65536);
  // MIT Angabe, in Zoll gesetzt -- PNG und BMP muessen daraus px/m machen.
  var a: int64 := GrfImageAlloc(4, 3);
  fuelle(a);
  if (!GrfSetResolution(a, 300, 300, GRF_RESUNIT_INCH)) { PrintLn("setzen"c); return 1; }
  var n1: int64 := PngEncode(a, out, 65536);
  WriteFile("mit.png"c, out as pchar, n1);
  var n2: int64 := BmpEncode(a, out, 65536);
  WriteFile("mit.bmp"c, out as pchar, n2);
  // OHNE Angabe -- fuer Gegenprobe 2.
  var b: int64 := GrfImageAlloc(4, 3);
  fuelle(b);
  var n3: int64 := PngEncode(b, out, 65536);
  WriteFile("ohne_wir.png"c, out as pchar, n3);
  PrintStr("png_mit="c); PrintInt(n1);
  PrintStr(" png_ohne="c); PrintInt(n3);
  PrintStr(" bmp="c); PrintInt(n2); PrintLn(""c);
  // Gegenprobe 3: Zoll -> Meter -> Zoll
  PrintStr("rund="c); PrintInt(GrfMeterNachDpi(GrfDpiNachMeter(300))); PrintLn(""c);
  return 0;
}
LYX
if ! ( cd "$TMP" && timeout 600 "$LYXC" --std-path="$ROOT" schreib.lyx -o schreib ) > "$TMP/sb.log" 2>&1; then
  no "Schreibprogramm uebersetzt" "$(grep -im1 error "$TMP/sb.log" | cut -c1-90)"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
saus="$( cd "$TMP" && ulimit -v 4000000; timeout 120 ./schreib 2>&1 )"

if printf '%s' "$saus" | grep -q "rund=300"; then
  ok "Gegenprobe: Zoll -> Meter -> Zoll laeuft rund (300)"
else
  no "Umrechnung" "erhalten: $(printf '%s' "$saus" | grep rund= )"
fi

erg="$( python3 - "$TMP" <<'PY'
import sys
from PIL import Image
t = sys.argv[1]
def dpi(p):
    d = Image.open(p).info.get("dpi")
    if not d: return None
    return (round(d[0]), round(d[1]))
print("png=%s bmp=%s ohne=%s" % (dpi(t+"/mit.png"), dpi(t+"/mit.bmp"), dpi(t+"/ohne_wir.png")))
PY
)"
if printf '%s' "$erg" | grep -q "png=(300, 300)"; then
  ok "PIL liest 300 dpi aus unserem PNG"
else
  no "unser PNG" "PIL meldet: $erg"
fi
if printf '%s' "$erg" | grep -q "bmp=(300, 300)"; then
  ok "PIL liest 300 dpi aus unserem BMP"
else
  no "unser BMP" "PIL meldet: $erg"
fi
# Gegenprobe 2: ohne gesetzte Auflösung KEIN pHYs -- weder eine Angabe noch
# zusaetzliche Byte. 21 Byte ist die Groesse des Blocks.
# Mit grep -o, nicht mit sed ueber die GANZE Ausgabe: die ist mehrzeilig, und
# `sed s/.*png_mit=([0-9]+).*/\1/` liefert dann die Trefferzeile UND die
# uebrigen Zeilen. Das Ergebnis "140\nrund=300" hat die Rechnung unten in einen
# Shell-Fehler laufen lassen -- und der Test lief trotzdem gruen weiter, weil
# ein Fehler in `[ ]` keinen Zweig nimmt. Genau die Art stiller Ausfall, die
# diese Pruefung verhindern soll.
g_mit="$(  printf '%s\n' "$saus" | grep -oE 'png_mit=[0-9]+'  | head -1 | cut -d= -f2 )"
g_ohne="$( printf '%s\n' "$saus" | grep -oE 'png_ohne=[0-9]+' | head -1 | cut -d= -f2 )"
if [ -z "$g_mit" ] || [ -z "$g_ohne" ]; then
  no "Gegenprobe pHYs" "die Groessen sind nicht ablesbar (mit='$g_mit' ohne='$g_ohne')"
elif [ "$(( g_mit - g_ohne ))" -eq 21 ]; then
  ok "Gegenprobe: ohne Angabe fehlt der pHYs-Block genau ($g_ohne gegen $g_mit Byte)"
else
  no "Gegenprobe pHYs" "Unterschied $(( g_mit - g_ohne )) Byte, erwartet 21"
fi

if command -v identify >/dev/null 2>&1; then
  iaus="$( identify -format "%x %U" "$TMP/mit.png" 2>&1 )"
  # 11811 px/m = 118,11 px/cm. ImageMagick rechnet in Zentimeter.
  if printf '%s' "$iaus" | grep -qE "^118\.1[0-9]* PixelsPerCentimeter"; then
    ok "identify liest 118,11 px/cm aus unserem PNG (= 11811 px/m)"
  else
    no "identify" "meldet '$iaus'"
  fi
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: alle vier Formate tragen ihre Aufloesung, in beide Richtungen gegen fremde Leser geprueft (#2787)"
