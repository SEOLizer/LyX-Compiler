#!/usr/bin/env bash
# #3381: JPEG mit Restart-Intervall (DRI/RSTn).
#
# Gemessen am WERT: dieselben Koeffizienten (ImageMagick/libjpeg, gleiche Quantisierung) einmal
# ohne und einmal mit Restart-Intervall, einmal Baseline und einmal progressiv, muessen mit dem
# Lyx-Dekoder BYTEGLEICH dasselbe Bild ergeben -- bei 4:2:0 (zwei Chroma-Abtastfaktoren, MCU
# aus 6 Bloecken) und bei 4:4:4. Vorher: Baseline mit DRI wurde abgewiesen (die RSTn-Marken
# wurden nur weggeworfen, DC-Vorhersage und Byteausrichtung nicht zurueckgesetzt); progressiv mit
# Restart war richtig, aber nie mit 4:2:0 gemessen.
# CMYK (#3424, am Wert): vier Komponenten, Baseline und progressiv mit APP14-Transform 2 (YCCK,
# ImageMagick-Standard) und Baseline mit Transform 0 (Pillow); gegen ImageMagick gemessen: Mittel <= 2,
# Maximum <= 6 Stufen je Kanal. Gemessen mit 1x1-Abtastung: Chroma-Hochsampling (naechster Nachbar)
# weicht von libjpeg ab, bei RGB 4:2:0 ebenso (Mittel 7, Maximum 62 gegen ImageMagick); benannter Rest.
# Adobe-Transform 1 mit vier Komponenten bleibt abgewiesen (nicht geprueft).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }
if ! command -v convert >/dev/null 2>&1 || ! python3 -I -c "import PIL" >/dev/null 2>&1; then
  echo "SKIP ImageMagick/Pillow fehlt"; echo "--- 0 PASS, 0 FAIL"; exit 0
fi
python3 -I - "$TMP" <<'PY'
import sys, random
from PIL import Image
random.seed(1)
im = Image.new('RGB', (70, 51))
im.putdata([((x*4+y) % 256, (y*5) % 256, (x*y) % 200 + random.randint(0, 30)) for y in range(51) for x in range(70)])
im.save(sys.argv[1] + '/src.png')
PY
cd "$TMP" || exit 1
for sf in 2x2 1x1; do
  convert src.png -quality 85 -sampling-factor $sf                                           "k${sf}_b0.jpg"
  convert src.png -quality 85 -sampling-factor $sf -define jpeg:restart-interval=2           "k${sf}_br.jpg"
  convert src.png -quality 85 -sampling-factor $sf -interlace Plane -define jpeg:restart-interval=2 "k${sf}_pr.jpg"
  python3 -I -c "
import sys
b=open('k${sf}_br.jpg','rb').read(); p=open('k${sf}_pr.jpg','rb').read()
sys.exit(0 if (b'\xff\xdd' in b and b'\xff\xd0' in b and b'\xff\xc0' in b and b'\xff\xc2' in p and b'\xff\xd1' in p) else 1)" \
    || { echo "SKIP $sf: ImageMagick erzeugt kein JPEG mit Restart-Marken"; rm -f "k${sf}"_*.jpg; }
done
convert src.png -colorspace CMYK -sampling-factor 1x1,1x1,1x1,1x1 -quality 85 cmyk_b.jpg
convert src.png -colorspace CMYK -sampling-factor 1x1,1x1,1x1,1x1 -quality 85 -interlace Plane cmyk_p.jpg
python3 -I -c "
from PIL import Image
Image.open('src.png').convert('CMYK').save('cmyk_t0.jpg', quality=85)" || true

cat > dec.lyx <<'EOF2'
unit main;
import std.io;
import std.alloc;
import std.fs;
import std.image.core;
import std.image.jpeg;
fn main(argc: int64, argv: int64): int64 {
  var img: int64 := GrfImageLeer();
  if (JpegDecodeFile(peek64(argv + 8), 0, img) != 1) { PrintStrLn("DECODE-FEHLER"c); return 1; }
  var w: int64 := peek64(img + GRF_OFF_WIDTH);
  var h: int64 := peek64(img + GRF_OFF_HEIGHT);
  var px: int64 := peek64(img + GRF_OFF_PIXELS);
  var out: int64 := alloc(w * h * 4 + 64);
  var i: int64 := 0;
  while (i < w * h * 4) { poke8(out + i, peek8(px + i)); i += 1; }
  WriteFile(peek64(argv + 16) as pchar, out as pchar, w * h * 4);
  PrintStr("ok "c); PrintInt(w); PrintStr("x"c); PrintInt(h); PrintStr("\n"c);
  return 0;
}
EOF2
(cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/dec.lyx" -o "$TMP/dec") >"$TMP/dec.log" 2>&1 || { nok "Dekodierprogramm uebersetzt nicht" "$(grep -m1 -i error "$TMP/dec.log")"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }
dek() { ( ulimit -v 4000000; timeout 120 ./dec "$1.jpg" "$1.raw" ) > "$1.out" 2>&1; grep -q '^ok 70x51' "$1.out"; }

for sf in 2x2 1x1; do
  [ -f "k${sf}_b0.jpg" ] || continue
  dek "k${sf}_b0" || { nok "$sf: Baseline ohne Restart dekodiert" "$(head -1 k${sf}_b0.out)"; continue; }
  if dek "k${sf}_br"; then
    cmp -s "k${sf}_b0.raw" "k${sf}_br.raw" && ok "$sf: Baseline mit Restart-Intervall == ohne, byteweise ($(stat -c %s k${sf}_br.raw) Byte)" || nok "$sf: Baseline mit Restart weicht ab" "$(cmp k${sf}_b0.raw k${sf}_br.raw 2>&1 | head -1)"
  else nok "$sf: Baseline mit Restart-Intervall dekodiert nicht" "$(head -1 k${sf}_br.out)"; fi
  if dek "k${sf}_pr"; then
    cmp -s "k${sf}_b0.raw" "k${sf}_pr.raw" && ok "$sf: progressiv mit Restart-Intervall == Baseline, byteweise" || nok "$sf: progressiv mit Restart weicht ab" "$(cmp k${sf}_b0.raw k${sf}_pr.raw 2>&1 | head -1)"
  else nok "$sf: progressiv mit Restart dekodiert nicht" "$(head -1 k${sf}_pr.out)"; fi
done

# CMYK gegen ImageMagick (Umrechnung je Kanal, Mittel und Maximum)
for n in cmyk_b cmyk_p cmyk_t0; do
  [ -f "$n.jpg" ] || continue
  if ! convert "$n.jpg" -colorspace sRGB rgb:"$n.ref" 2>/dev/null; then nok "$n: ImageMagick-Referenz fehlt"; continue; fi
  if dek "$n"; then
    if python3 -I - "$n.ref" "$n.raw" <<'PY'
import sys
ref = open(sys.argv[1], 'rb').read(); got = open(sys.argv[2], 'rb').read()
n = 70 * 51
assert len(ref) == n * 3 and len(got) == n * 4, (len(ref), len(got))
d = [abs(ref[i * 3 + k] - got[i * 4 + k]) for i in range(n) for k in range(3)]
print("mittel %.2f maximum %d" % (sum(d) / len(d), max(d)))
sys.exit(0 if sum(d) / len(d) <= 2 and max(d) <= 6 else 1)
PY
    then ok "$n: CMYK stimmt mit ImageMagick ueberein (Mittel <= 2, Maximum <= 6)"
    else nok "$n: CMYK weicht von ImageMagick ab"; fi
  else nok "$n: CMYK wird nicht dekodiert" "$(head -1 "$n.out")"; fi
done
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
