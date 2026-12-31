#!/usr/bin/env bash
# tests/image_jpeg_cmyk_3440_test.sh — CMYK-JPEG: Ebenen-Hochrechnung wie libjpeg (#3440).
#
# Gemessen wird der WERT: die RGB-Pixel des Lyx-Dekoders werden gegen die Ebenen
# gehalten, die libjpeg fuer dieselbe Datei liefert (Pillow, bzw. ImageMagick),
# mit der Ausgaberechnung R = C*K/255 (Tinte).
#
# Faelle:
#   Pillow (Adobe-Transform 0, CMYK): 4:4:4, 4:2:2, 4:2:0, ungerade Groesse, Breite 3.
#     Grenze max 2. Vorher bis 15 (4:2:0), Mittel 1.7.
#   ImageMagick (Transform 2, YCCK): 1x2 vertikal, 2x1, 2x2 progressiv, 4x1 (ganzzahlig,
#     Replikation), 1x1 als Kontrolle. Grenze max 4 (gemessen 3):
#     die IDCT rundet anders als libjpeg; die YCC-Umrechnung ist seit #3489 gleich.
#     Vorher bis 13 (1x2 / 2x1), 15 (2x2 progressiv).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

if ! python3 -c "import PIL" >/dev/null 2>&1; then
  echo "SKIP Pillow fehlt -- der Vergleich mit libjpeg entfaellt"
  echo "--- 0 PASS, 0 FAIL"; exit 0
fi

cat > "$TMP/dec.lyx" <<'EOL'
unit tests.jpgcmyk3440;
import std.alloc;
import std.io;
import std.image.core;
import std.image.jpeg;

fn arg(argv: int64, i: int64): pchar { return peek64(argv + i * 8) as pchar; }

fn main(argc: int64, argv: int64): int64 {
  var inp: pchar := arg(argv, 1);
  var img: int64 := alloc(GRF_SIZE);
  poke64(img + GRF_OFF_WIDTH, 0);
  poke64(img + GRF_OFF_HEIGHT, 0);
  var rc: int64 := JpegDecodeFile(inp as int64, StrLen(inp), img);
  if (rc == 0) { return 1; }
  var w: int64 := peek64(img + GRF_OFF_WIDTH);
  var h: int64 := peek64(img + GRF_OFF_HEIGHT);
  var px: int64 := peek64(img + GRF_OFF_PIXELS);
  var fd: int64 := open(arg(argv, 2), 577, 420);
  write(fd, px, w * h * 4);
  close(fd);
  return 0;
}
EOL

if ! (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/dec.lyx" -o "$TMP/dec") >"$TMP/b.log" 2>&1; then
  no "Uebersetzung" "$(grep -i error "$TMP/b.log" | head -1)"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi

# Vergleich: Dekoder-Ausgabe gegen libjpeg-Ebenen derselben Datei. Gibt "max mittel" aus.
vergleich() {
  python3 -I - "$1" "$2" <<'PYEOF'
import sys
from PIL import Image
im = Image.open(sys.argv[1]); W, H = im.size
ours = open(sys.argv[2], 'rb').read()
ref = im.tobytes()
mx = 0; tot = 0; n = 0
for i in range(W * H):
    c, m, y, k = [255 - b for b in ref[4*i:4*i+4]]
    exp = (c * k // 255, m * k // 255, y * k // 255)
    for j in range(3):
        d = abs(ours[4*i + j] - exp[j]); mx = max(mx, d); tot += d; n += 1
print("%d %.3f" % (mx, tot / n))
PYEOF
}

# Fall: Name Breite Hoehe Grenze Quelle; Erzeugung ueber Pillow oder ImageMagick.
fall() {
  local name="$1" W="$2" H="$3" grenze="$4" quelle="$5"; shift 5
  if [ "$quelle" = pillow ]; then
    local sub="$1"
    python3 -I - "$TMP/$name.jpg" "$W" "$H" "$sub" <<'PYEOF'
import sys
from PIL import Image
path, W, H, sub = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
im = Image.new('CMYK', (W, H)); px = im.load()
for y in range(H):
    for x in range(W):
        px[x, y] = ((x*255)//max(W-1,1), (y*255)//max(H-1,1), ((x+y)*255)//max(W+H-2,1), 40 if (x//16+y//16)%2 else 0)
im.save(path, 'JPEG', quality=90, subsampling=sub)
PYEOF
  else
    if [ ! -f "$TMP/src.tif" ]; then
      python3 -I - "$TMP/src.tif" "$W" "$H" <<'PYEOF'
import sys
from PIL import Image
W, H = int(sys.argv[2]), int(sys.argv[3])
im = Image.new('CMYK', (W, H)); px = im.load()
for y in range(H):
    for x in range(W):
        px[x, y] = ((x*255)//max(W-1,1), (y*255)//max(H-1,1), ((x+y)*255)//max(W+H-2,1), 40 if (x//16+y//16)%2 else 0)
im.save(sys.argv[1])
PYEOF
    fi
    magick "$TMP/src.tif" "$@" "$TMP/$name.jpg" >/dev/null 2>&1 || { no "$name erzeugen" "magick schlug fehl"; return; }
  fi
  if ! (ulimit -v 4000000; timeout 60 "$TMP/dec" "$TMP/$name.jpg" "$TMP/$name.rgba") >/dev/null 2>&1; then
    no "$name dekodieren" "rc != 1 oder Absturz"; return
  fi
  local mess mx mean
  mess="$(vergleich "$TMP/$name.jpg" "$TMP/$name.rgba")"
  mx="${mess%% *}"; mean="${mess#* }"
  if [ "$mx" -le "$grenze" ]; then
    ok "$name ($W x $H, $quelle): Pixel wie libjpeg (max $mx, mittel $mean, Grenze $grenze)"
  else
    no "$name ($W x $H, $quelle)" "max $mx > $grenze, mittel $mean"
  fi
}

fall c444  96 80 2 pillow 0
fall c422  96 80 2 pillow 1
fall c420  96 80 2 pillow 2
fall c422odd 97 81 2 pillow 1
fall c420odd 97 81 2 pillow 2
fall c422w3   3  3 2 pillow 1
fall c420w3   3  3 2 pillow 2

# #3489: CMYK ohne APP14 -- libjpeg/Pillow lesen die Werte wie mit Adobe-Marke.
python3 -I - "$TMP/c444.jpg" "$TMP/noadobe.jpg" <<'PYEOF'
import sys, struct
d = open(sys.argv[1], 'rb').read()
i = d.index(b'\xff\xee'); n = struct.unpack('>H', d[i+2:i+4])[0]
open(sys.argv[2], 'wb').write(d[:i] + d[i+2+n:])
PYEOF
if (ulimit -v 4000000; timeout 60 "$TMP/dec" "$TMP/noadobe.jpg" "$TMP/noadobe.rgba") && cmp -s "$TMP/noadobe.rgba" "$TMP/c444.rgba"; then
  ok "CMYK ohne APP14: dieselben Pixel wie mit"
else no "CMYK ohne APP14" "Pixel weichen ab oder rc != 1"; fi

if command -v magick >/dev/null 2>&1; then
  fall m11   96 80 4 magick -sampling-factor 1x1
  fall mh2   96 80 4 magick -sampling-factor 2x1
  fall mv2   96 80 4 magick -sampling-factor 1x2
  fall m22p  96 80 4 magick -interlace Plane -sampling-factor 2x2
  fall mh4   96 80 4 magick -sampling-factor 4x1
  # #3489: einfarbige 8x8-Bloecke -- die IDCT ist hier exakt, gemessen wird nur
  # die YCCK-Umrechnung. Sie muss auf den Wert wie libjpeg runden (vorher bis 2).
  python3 -I - "$TMP/flach.tif" <<'PYEOF'
import sys, random
from PIL import Image
r = random.Random(1); im = Image.new('CMYK', (128, 128))
for by in range(16):
    for bx in range(16):
        im.paste(tuple(r.randrange(256) for _ in range(4)), (bx*8, by*8, bx*8+8, by*8+8))
im.save(sys.argv[1])
PYEOF
  cp "$TMP/flach.tif" "$TMP/src.tif"
  fall flach 128 128 0 magick -sampling-factor 1x1 -quality 100
else
  echo "SKIP magick fehlt -- die YCCK-Faelle (1x2, 2x1, progressiv, 4x1) entfallen"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
