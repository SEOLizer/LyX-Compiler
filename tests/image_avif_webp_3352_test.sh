#!/usr/bin/env bash
# #3352: AvifDecode/WebpDecode und die Fassade ImageDecodeFromMem an ECHTEN Dateien.
#
#  - WebP lossless: die Fassade liefert Pixel (rc 1), Eckpixel stimmen mit der Quelle ueberein
#    (bitgenau; die volle Pruefsumme-Messung steht in webp_vp8l_3042_test.sh).
#  - WebP lossy (VP8, #3418): Pixel ueber die Fassade, drei Eckpixel gleich Pillow/libwebp.
#  - AVIF (ImageMagick): AV1-Dekoder fehlt -- rc 0, Pixelzeiger/-laenge 0 trotz Vorbelegung,
#    Masse aus ispe richtig. Kein Scheinbild.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }
if ! python3 -I -c "import PIL" >/dev/null 2>&1; then echo "SKIP Pillow fehlt"; echo "--- 0 PASS, 0 FAIL"; exit 0; fi
python3 -I - "$TMP" <<'PY'
import sys
from PIL import Image
t = sys.argv[1]
im = Image.new("RGB", (33, 17))
im.putdata([((x * 7) % 256, (y * 13) % 256, (x * y) % 256) for y in range(17) for x in range(33)])
im.save(t + "/ll.webp", lossless=True)
im.save(t + "/ly.webp", quality=80)
ly = Image.open(t + "/ly.webp").convert("RGB")
open(t + "/erwartet_ly.txt", "w").write("%d %d %d\n" % ly.getpixel((0, 0)) + "%d %d %d\n" % ly.getpixel((32, 16)) + "%d %d %d\n" % ly.getpixel((5, 9)))
im.save(t + "/q.png")
open(t + "/erwartet_ll.txt", "w").write("%d %d %d\n" % im.getpixel((0, 0)) + "%d %d %d\n" % im.getpixel((32, 16)) + "%d %d %d\n" % im.getpixel((5, 9)))
PY
HAVE_AVIF=0
if command -v convert >/dev/null 2>&1 && convert "$TMP/q.png" "$TMP/a.avif" >/dev/null 2>&1 && [ -s "$TMP/a.avif" ]; then HAVE_AVIF=1; fi

cat > "$TMP/p.lyx" <<'EOF2'
unit main;
import std.io;
import std.alloc;
import std.fs;
import std.image.core;
import std.image.image;
fn main(argc: int64, argv: int64): int64 {
  var path: int64 := peek64(argv + 8);
  var img: int64 := GrfImageLeer();
  poke64(img + GRF_OFF_PIXELS, 777);   // Vorbelegung: darf nach einem Fehler nicht stehen bleiben
  poke64(img + GRF_OFF_PIXLEN, 777);
  var rc: int64 := ImageDecode(path as pchar, 0, img);
  PrintStr("rc="c); PrintInt(rc); PrintStr("\n"c);
  PrintStr("w="c); PrintInt(peek64(img + GRF_OFF_WIDTH)); PrintStr(" h="c); PrintInt(peek64(img + GRF_OFF_HEIGHT)); PrintStr("\n"c);
  var px: int64 := peek64(img + GRF_OFF_PIXELS);
  PrintStr("pixptr0="c); if (px == 0) { PrintStr("1"c); } else { PrintStr("0"c); } PrintStr("\n"c);
  PrintStr("pixlen="c); PrintInt(peek64(img + GRF_OFF_PIXLEN)); PrintStr("\n"c);
  if (px != 0) {
    var xs: int64 := 0;
    while (xs < 3) {
      var x: int64 := 0; var y: int64 := 0;
      if (xs == 1) { x := 32; y := 16; }
      if (xs == 2) { x := 5; y := 9; }
      var o: int64 := px + (y * peek64(img + GRF_OFF_WIDTH) + x) * 4;
      PrintInt(peek8(o)); PrintStr(" "c); PrintInt(peek8(o + 1)); PrintStr(" "c); PrintInt(peek8(o + 2)); PrintStr("\n"c);
      xs += 1;
    }
  }
  return 0;
}
EOF2
(cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/p") >"$TMP/p.log" 2>&1 || { nok "Programm uebersetzt nicht" "$(grep -m1 -i error "$TMP/p.log")"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }
run() { ( ulimit -v 4000000; timeout 60 "$TMP/p" "$1" ) 2>&1; }

O="$(run "$TMP/ll.webp")"
if [ "$(echo "$O" | head -4 | tr '\n' '|')" = "rc=1|w=33 h=17|pixptr0=0|pixlen=2244|" ] && [ "$(echo "$O" | tail -3)" = "$(cat "$TMP/erwartet_ll.txt")" ]; then
  ok "WebP lossless ueber die Fassade: rc 1, 33x17, 2244 Byte, drei Pixel gleich der Quelle"
else nok "WebP lossless" "$(echo "$O" | tr '\n' '|')"; fi

O="$(run "$TMP/ly.webp")"
if [ "$(echo "$O" | head -4 | tr '\n' '|')" = "rc=1|w=33 h=17|pixptr0=0|pixlen=2244|" ] && [ "$(echo "$O" | tail -3)" = "$(cat "$TMP/erwartet_ly.txt")" ]; then
  ok "WebP lossy (VP8): rc 1, 33x17, 2244 Byte, drei Pixel gleich libwebp (Pillow)"
else nok "WebP lossy" "$(echo "$O" | tr '\n' '|')"; fi

if [ "$HAVE_AVIF" = 1 ]; then
  O="$(run "$TMP/a.avif")"
  [ "$(echo "$O" | tr '\n' '|')" = "rc=0|w=33 h=17|pixptr0=1|pixlen=0|" ] && ok "AVIF (AV1-Dekoder fehlt, benannter Rest): rc 0, keine Pixel, Masse 33x17 aus ispe" || nok "AVIF" "$(echo "$O" | tr '\n' '|')"
else echo "SKIP AVIF: ImageMagick kann kein AVIF schreiben"; fi
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
