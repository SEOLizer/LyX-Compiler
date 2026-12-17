#!/usr/bin/env bash
# tests/webp_vp8l_3042_test.sh — #3042: VP8L-lossless-Dekoder in std.image.webp.
#
# Gemessen wird der PIXELWERT, bitgenau gegen eine FREMDE Referenz (Pillow,
# also libwebp). Lossless heisst verlustfrei: hier ist keine Toleranz noetig,
# und genau das macht den Test scharf -- eine einzige falsche Bitposition im
# Huffman-Strom aendert die Pruefsumme.
#
# Warum Pruefsumme statt Stichprobe: ein Vergleich der ersten Pixel waere auch
# von einem Dekoder erfuellt, der nach der ersten Zeile aus dem Tritt geraet.
# Verglichen wird FNV-1a ueber ALLE Bytes, auf beiden Seiten gleich gerechnet.
#
# Die Faelle decken die Mittel des Formats ab, nicht nur "ein Bild":
#   einfarbig      Farbindizierung mit EINEM Palettenwert -> Huffman-Code mit
#                  einem einzigen Symbol, der NULL Bits verbraucht. Genau daran
#                  ist der erste Anlauf gescheitert.
#   schachbrett    Palette 2 -> 1 Bit je Pixel, acht Pixel in einem Gruenwert
#   verlauf        Praediktor
#   grauverlauf    Gruen-Subtraktion + Praediktor
#   rauschen       lange Huffman-Codes, viele Symbole, keine Transformation
#   streifen       Rueckverweise (LZ77) ueber Zeilengrenzen
#   gross          200x150 einfarbig -> lange Rueckverweise, 120000 Byte
#   viele_farben   320x240 mit Meta-Huffman (mehrere Codegruppen)
#   cache          wiederkehrende Farben -> Farbcache
#   alpha          Alphakanal
#   farbtransform  von Hand gebaute Datei: die Farbtransform waehlt kein
#                  Encoder von selbst, den Pfad deckt sonst nichts ab.
#                  Dass die Datei GUELTIG ist, bestaetigt Pillow selbst.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# #1933: ohne Pillow ist die Referenz nicht herstellbar -- dann SKIP statt
# eines gruenen Laufs, der nichts gemessen hat.
if ! python3 -c "import PIL" 2>/dev/null; then
  echo "SKIP: Pillow nicht verfuegbar — ohne Referenzdekoder ist der"
  echo "      Pixelvergleich nicht herstellbar (#1933)."
  echo "0 PASS, 0 FAIL (uebersprungen)"
  exit 0
fi

python3 - "$TMP" <<'PYEOF'
import sys, struct, random
from PIL import Image
T = sys.argv[1]
random.seed(42)

def save(name, im):
    im.save(f"{T}/{name}.webp", lossless=True, method=6)

im = Image.new("RGB", (8, 8), (255, 0, 0)); save("einfarbig", im)

im = Image.new("RGB", (8, 8)); p = im.load()
for y in range(8):
    for x in range(8): p[x, y] = (255, 0, 0) if (x + y) % 2 == 0 else (0, 0, 255)
save("schachbrett", im)

im = Image.new("RGB", (16, 16)); p = im.load()
for y in range(16):
    for x in range(16): p[x, y] = (x * 16, y * 16, (x * y) % 256)
save("verlauf", im)

im = Image.new("RGB", (128, 96)); p = im.load()
for y in range(96):
    for x in range(128):
        g = (x * 2 + y) % 256
        p[x, y] = (g, g, g)
save("grauverlauf", im)

im = Image.new("RGB", (40, 40)); p = im.load()
for y in range(40):
    for x in range(40):
        p[x, y] = (random.randint(0, 255), random.randint(0, 255), random.randint(0, 255))
save("rauschen", im)

im = Image.new("RGB", (80, 60)); p = im.load()
for y in range(60):
    for x in range(80):
        p[x, y] = (255, 0, 0) if (x // 4 + y // 4) % 2 == 0 else (0, 255, 0)
save("streifen", im)

save("gross", Image.new("RGB", (200, 150), (17, 99, 200)))

im = Image.new("RGB", (320, 240)); p = im.load()
for y in range(240):
    for x in range(320):
        if x < 160: p[x, y] = ((x * 7) % 256, (y * 3) % 256, 0)
        else:       p[x, y] = (random.randint(0, 255), 0, (y * 11) % 256)
save("viele_farben", im)

pal = [(255,0,0),(0,255,0),(0,0,255),(255,255,0),(0,255,255),(255,0,255),(128,128,128),(10,20,30)]
im = Image.new("RGB", (200, 200)); p = im.load()
for y in range(200):
    for x in range(200): p[x, y] = pal[(x * y + x + y) % 8]
save("cache", im)

im = Image.new("RGBA", (32, 32)); p = im.load()
for y in range(32):
    for x in range(32): p[x, y] = (x * 8 % 256, y * 8 % 256, 128, (x + y) * 4 % 256)
save("alpha", im)

# --- Farbtransform: von Hand gebaut ---------------------------------------
class BW:
    def __init__(self): self.bits = []
    def wb(self, v, n):
        for i in range(n): self.bits.append((v >> i) & 1)
    def out(self):
        b = bytearray()
        for i in range(0, len(self.bits), 8):
            v = 0
            for j, bit in enumerate(self.bits[i:i+8]): v |= bit << j
            b.append(v)
        return bytes(b)

def one_symbol(w, sym):
    w.wb(1, 1); w.wb(0, 1)
    if sym < 2: w.wb(0, 1); w.wb(sym, 1)
    else:       w.wb(1, 1); w.wb(sym, 8)

def pixel_codes(w, a, r, g, b):
    for s in (g, r, b, a): one_symbol(w, s)
    one_symbol(w, 0)

g2r, g2b, r2b = 200, 40, 230
GREEN, RED, BLUE, ALPHA = 100, 150, 60, 255
w = BW()
w.wb(7, 14); w.wb(7, 14); w.wb(0, 1); w.wb(0, 3)
w.wb(1, 1); w.wb(1, 2); w.wb(1, 3)
w.wb(0, 1); pixel_codes(w, 255, r2b, g2b, g2r)
w.wb(0, 1)
w.wb(0, 1); w.wb(0, 1); pixel_codes(w, ALPHA, RED, GREEN, BLUE)
payload = b'\x2f' + w.out()
chunk = b'VP8L' + struct.pack('<I', len(payload)) + payload
if len(payload) % 2: chunk += b'\x00'
open(f"{T}/farbtransform.webp", "wb").write(
    b'RIFF' + struct.pack('<I', 4 + len(chunk)) + b'WEBP' + chunk)

# --- Referenzpruefsummen ---------------------------------------------------
namen = ["einfarbig","schachbrett","verlauf","grauverlauf","rauschen","streifen",
         "gross","viele_farben","cache","alpha","farbtransform"]
with open(f"{T}/referenz.txt", "w") as f:
    for n in namen:
        b = Image.open(f"{T}/{n}.webp").convert("RGBA").tobytes()
        h = 2166136261
        for x in b: h = ((h ^ x) * 16777619) & 0xFFFFFFFF
        im = Image.open(f"{T}/{n}.webp")
        f.write(f"{n} {im.size[0]} {im.size[1]} {len(b)} {h}\n")
PYEOF

if [ ! -s "$TMP/referenz.txt" ]; then
  nok "Referenzdateien" "Pillow hat keine Testbilder erzeugt"
  echo "$PASS PASS, $FAIL FAIL"; exit 1
fi

# Lyx-Seite: dieselbe Pruefsumme ueber die dekodierten Pixel.
cat > "$TMP/dek.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.image.core;
import std.image.webp;
fn pruef(pfad: pchar) {
  var img: int64 := GrfImageLeer();
  var rc: int64 := WebpDecodeFile(pfad as int64, 0, img);
  PrintInt(rc); PrintStr(" ");
  PrintInt(peek64(img + GRF_OFF_WIDTH)); PrintStr(" ");
  PrintInt(peek64(img + GRF_OFF_HEIGHT)); PrintStr(" ");
  PrintInt(peek64(img + GRF_OFF_PIXLEN)); PrintStr(" ");
  var px: int64 := peek64(img + GRF_OFF_PIXELS);
  var hash: int64 := 2166136261;
  if (px != 0 && rc == 1) {
    var n: int64 := peek64(img + GRF_OFF_PIXLEN);
    var i: int64 := 0;
    while (i < n) {
      hash := (hash ^ peek8(px + i)) & 0xFFFFFFFF;
      hash := (hash * 16777619) & 0xFFFFFFFF;
      i += 1;
    }
  } else { hash := 0; }
  PrintInt(hash); PrintLn("");
}
fn main(): int64 {
  pruef(ARG_PFAD);
  return 0;
}
LYXEOF

while read -r name w h len hash; do
  sed "s|ARG_PFAD|\"$TMP/$name.webp\"c|" "$TMP/dek.lyx" > "$TMP/d_$name.lyx"
  if ! (ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$TMP/d_$name.lyx" -o "$TMP/d_$name" > "$TMP/c_$name.log" 2>&1); then
    nok "$name uebersetzt" "$(tail -2 "$TMP/c_$name.log")"
    continue
  fi
  got="$( (ulimit -v 4000000; timeout 120 "$TMP/d_$name") 2>&1 | tail -1 )"
  erwartet="1 $w $h $len $hash"
  if [ "$got" = "$erwartet" ]; then
    ok "$name: $w x $h, $len Byte, Pruefsumme stimmt mit libwebp ueberein"
  else
    nok "$name" "erwartet '$erwartet', bekommen '$got'"
  fi
done < "$TMP/referenz.txt"

# Gegenseite 1: VP8 (lossy) wird dekodiert (#3418), Pruefsumme gegen libwebp.
# Der vollstaendige VP8-Test steht in webp_vp8_3418_test.sh.
python3 - "$TMP" <<'PYEOF'
import sys
from PIL import Image
T = sys.argv[1]
Image.new("RGB", (16, 16), (10, 200, 30)).save(f"{T}/lossy.webp", lossless=False, quality=80)
b = Image.open(f"{T}/lossy.webp").convert("RGBA").tobytes()
h = 2166136261
for x in b: h = ((h ^ x) * 16777619) & 0xFFFFFFFF
open(f"{T}/lossy_ref.txt", "w").write(f"1 16 16 {len(b)} {h}\n")
PYEOF
if [ -f "$TMP/lossy.webp" ]; then
  sed "s|ARG_PFAD|\"$TMP/lossy.webp\"c|" "$TMP/dek.lyx" > "$TMP/d_lossy.lyx"
  if (ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$TMP/d_lossy.lyx" -o "$TMP/d_lossy" > /dev/null 2>&1); then
    got="$( (ulimit -v 4000000; timeout 60 "$TMP/d_lossy") 2>&1 | tail -1 )"
    rc_lossy="${got%% *}"
    # VP8 (#3418) wird dekodiert: Masse, Bytelaenge und Pruefsumme gleich libwebp (Pillow).
    if [ "$got" = "$(cat "$TMP/lossy_ref.txt")" ]; then
      ok "Gegenseite: VP8 lossy dekodiert, Pruefsumme gleich libwebp"
    else
      nok "Gegenseite VP8 lossy" "erwartet '$(cat "$TMP/lossy_ref.txt")', bekommen '$got'"
    fi
  fi
fi

# Gegenseite 2: eine verstuemmelte VP8L-Datei darf nicht als Erfolg gelten.
# Gemessen wird die WIRKUNG (rc=0 und keine Pixel), nicht eine Meldung.
head -c 30 "$TMP/verlauf.webp" > "$TMP/kaputt.webp"
sed "s|ARG_PFAD|\"$TMP/kaputt.webp\"c|" "$TMP/dek.lyx" > "$TMP/d_kaputt.lyx"
if (ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$TMP/d_kaputt.lyx" -o "$TMP/d_kaputt" > /dev/null 2>&1); then
  got="$( (ulimit -v 4000000; timeout 60 "$TMP/d_kaputt") 2>&1 | tail -1 )"
  rc_k="${got%% *}"
  len_k="$(echo "$got" | awk '{print $4}')"
  if [ "$rc_k" = "0" ] && [ "$len_k" = "0" ]; then
    ok "Gegenseite: abgeschnittene Datei scheitert, ohne Pixel zu behaupten"
  else
    nok "Gegenseite abgeschnitten" "rc=$rc_k len=$len_k, erwartet 0/0 (Ausgabe: $got)"
  fi
fi

echo "----"
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
