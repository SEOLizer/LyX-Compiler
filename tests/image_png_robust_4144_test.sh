#!/usr/bin/env bash
# #4144: PngDecode brach bei falscher Chunk-Laenge ab und begrenzte die Bildgroesse nicht.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/bild_mutation.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
bild_bau png PngDecode

# Repros aus dem Issue (woertlich)
echo 'iVBORw0KGgoAAAANSUhEUgAAAAkAAAAHCAIAAABV+fA3ALoAHklEQVQI12P8z4ATsFxl0MIpd41Bm576GBkYcLoUAA6eBxRAHyJ1AAAAAElFTkSuQmCC' | base64 -d > "$TMP/crash.png"
echo 'iVBORw0KGgoAAAANSUhEUgAAAAkAdAAHCAIAAABV+fA3AAAAHklEQVQI12P8z4ATsFxl0MIpd41Bm576GBkYcLoUAA6eBxRAHyJ1AAAAAElFTkSuQmCC' | base64 -d > "$TMP/big.png"

# Gueltig: RGB und 16 Bit (ImageMagick/Pillow); Erwartung = Pixel vor dem Fix
base64 -d > "$TMP/p.png" <<'B64'
iVBORw0KGgoAAAANSUhEUgAAAAkAAAAHCAIAAABV+fA3AAAAz0lEQVR4nAHEADv/ANHf7YSXuOh0
2u/vpBIUDkTOHwjG9FvNZRH/NwDQcd8/4tPy93rbyTMLWq6JJs7Lzb/PXTWY/BwBKtUVg5wZbB4f
Tbl5G8SqJFLIOOaCma0qFMkrAEoZxT7vV6LcuVRtvLUcEysHW8edyvmcWtRJ+QJirtqHVzkQJui4
VB1YiRRgAg19/hDF925It40BvYD0VGwdOdok8PWND+uTuys+k6b900iCYfB2ASQRoydQLOu7EZ+E
GWnK8lnY8R+PEzzXWyse6OP4X8oPtSKwAAAAAElFTkSuQmCC
B64
base64 -d > "$TMP/p16.png" <<'B64'
iVBORw0KGgoAAAANSUhEUgAAAAkAAAAHEAIAAAAFaSx0AAAAIGNIUk0AAHomAACAhAAA+gAAAIDo
AAB1MAAA6mAAADqYAAAXcJy6UTwAAAAGYktHRP///////wlY99wAAAAldEVYdGRhdGU6Y3JlYXRl
ADIwMjYtMTItMjhUMTc6NDI6MjQrMDA6MDAqq2myAAAAJXRFWHRkYXRlOm1vZGlmeQAyMDI2LTEy
LTI4VDE3OjQyOjI0KzAwOjAwW/bRDgAAACh0RVh0ZGF0ZTp0aW1lc3RhbXAAMjAyNi0xMi0yOFQx
Nzo0MjoyNCswMDowMAzj8NEAAABRSURBVBjTnY/RDYAwCAXvJU5T15F9Ok87D/PgR001UWPw/iDA
PRTBD+QGpR/VOKHvtcUN1pa2VaDe2iO6Xr0yg5a3lQ6+EYDQ/O+Jy4zOSBl2AxUUAYH9OmYAAAAA
SUVORK5CYII=
B64

bild_erwarte "falsche Chunk-Laenge liefert 0"   png "$TMP/crash.png" "0"
bild_erwarte "9 x 7602183 aus 87 Byte liefert 0" png "$TMP/big.png"  "0"
bild_erwarte "RGB 8 Bit pixelgleich"  png "$TMP/p.png"   "1 9 7 2211945596"
bild_erwarte "RGB 16 Bit pixelgleich" png "$TMP/p16.png" "1 9 7 1074245739"
for f in crash big p p16; do bild_mutiere "$f" png "$TMP/$f.png"; done
exit $FEHL
