#!/usr/bin/env bash
# tests/image_jpeg_cmyk_3440_test.sh — CMYK-JPEG: Chroma-/Ebenen-Hochrechnung wie libjpeg (#3440).
#
# Gemessen wird der WERT: die RGB-Pixel des Lyx-Dekoders werden gegen die Ebenen
# gehalten, die Pillow (libjpeg-turbo) fuer dieselbe Datei liefert, mit derselben
# Ausgaberechnung R = C*K/255 (Tinte). Faelle: 4:4:4 (Kontrolle), 4:2:2 und 4:2:0
# (Hochrechnung), ungerade Groesse (Randregeln), Breite 3 (libjpeg: Replikation,
# nicht fancy). Vorher wich 4:2:0 bis 15 Stufen (Mittel 1.7) ab; Grenze hier max 2.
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

for fall in "c444:96:80:0" "c422:96:80:1" "c420:96:80:2" "c422odd:97:81:1" "c420odd:97:81:2" "c422w3:3:3:1" "c420w3:3:3:2"; do
  IFS=: read name W H SUB <<< "$fall"
  python3 -I - "$TMP/$name.jpg" "$W" "$H" "$SUB" <<'PYEOF'
import sys
from PIL import Image
path, W, H, sub = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
im = Image.new('CMYK', (W, H)); px = im.load()
for y in range(H):
    for x in range(W):
        px[x, y] = ((x*255)//max(W-1,1), (y*255)//max(H-1,1), ((x+y)*255)//max(W+H-2,1), 40 if (x//16+y//16)%2 else 0)
im.save(path, 'JPEG', quality=90, subsampling=sub)
PYEOF
  if ! (ulimit -v 4000000; timeout 60 "$TMP/dec" "$TMP/$name.jpg" "$TMP/$name.rgba") >/dev/null 2>&1; then
    no "$name dekodieren" "rc != 1 oder Absturz"; continue
  fi
  mess="$(python3 -I - "$TMP/$name.jpg" "$TMP/$name.rgba" <<'PYEOF'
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
)"
  mx="${mess%% *}"; mean="${mess#* }"
  if [ "$mx" -le 2 ]; then
    ok "$name ($W x $H, Abtastung $SUB): Pixel stimmen mit libjpeg ueberein (max $mx, mittel $mean)"
  else
    no "$name ($W x $H, Abtastung $SUB)" "max $mx > 2, mittel $mean"
  fi
done

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
