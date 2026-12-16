#!/usr/bin/env bash
# #3371: std.image.jpeg dekodiert progressive JPEGs (SOF2).
#
# Vorher gab JpegMeta und JpegDecode bei SOF2 still 0 zurueck.
#
# Gemessen wird der WERT, und zwar zweifach:
#   1. dieselben Koeffizienten ergeben dasselbe Bild: Pillow legt ein Bild einmal
#      als Baseline und einmal als progressives JPEG ab (gleiche Quantisierung,
#      also gleiche quantisierte Koeffizienten, nur anders ueber Durchgaenge
#      verteilt). Beide Dateien muessen mit dem Lyx-Dekoder BYTEGLEICH
#      herauskommen -- das prueft DC-Erst- und Verfeinerungsdurchgang, AC-Erst-
#      und Verfeinerungsdurchgang samt EOB-Laeufen, ohne dass das Chroma-
#      Aufloesungsverfahren hineinspielt (Baseline-Weg ist in
#      image_jpeg_3041_test.sh gegen Pillow gemessen).
#   2. 4:4:4 und Graustufe mit Restart-Intervall gegen Pillow (Toleranz wie dort).
# Und die Gegenseite: abgeschnittene progressive Datei wird abgewiesen (rc 0),
# kein Absturz.
# Ohne Python/Pillow/ImageMagick entfaellt der jeweilige Teil (SKIP, wird gemeldet).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

if ! python3 -I -c "import PIL" >/dev/null 2>&1; then
  echo "SKIP Pillow fehlt"; echo "--- 0 PASS, 0 FAIL"; exit 0
fi

python3 -I - "$TMP" <<'PYEOF'
import sys, random
from PIL import Image
T = sys.argv[1]
random.seed(3)
def g(w, h):
    im = Image.new('RGB', (w, h))
    im.putdata([((x*4+y) % 256, (y*5) % 256, (x*y) % 200 + random.randint(0, 30)) for y in range(h) for x in range(w)])
    return im
for name, im, kw in [('a420', g(64, 48), {}), ('a444', g(64, 48), {'subsampling': 0}),
                     ('aodd', g(37, 29), {'optimize': True}), ('a422', g(70, 51), {'subsampling': 1}),
                     ('agrau', g(40, 24).convert('L'), {})]:
    im.save(T+'/'+name+'_b.jpg', quality=85, **kw)
    im.save(T+'/'+name+'_p.jpg', quality=85, progressive=True, **kw)
sm = Image.new('RGB', (64, 48))
sm.putdata([((x*4) % 256, (y*5) % 256, 128) for y in range(48) for x in range(64)])
sm.save(T+'/s444.jpg', quality=90, subsampling=0)
sm.convert('L').save(T+'/sgrau.jpg', quality=90)
PYEOF

cat > "$TMP/dec.vorlage" <<'EOF'
unit main;
import std.io;
import std.alloc;
import std.fs;
import std.image.core;
import std.image.jpeg;
fn main(): int64 {
  var img: int64 := GrfImageLeer();
  if (JpegDecodeFile("@@IN@@"c as int64, 0, img) != 1) { PrintStrLn("DECODE-FEHLER"c); return 1; }
  var w: int64 := peek64(img + GRF_OFF_WIDTH);
  var h: int64 := peek64(img + GRF_OFF_HEIGHT);
  var px: int64 := peek64(img + GRF_OFF_PIXELS);
  var out: int64 := alloc(w * h * 3 + 64);
  var n: int64 := 0;
  var i: int64 := 0;
  while (i < w * h) {
    poke8(out + n, peek8(px + i * 4));     n += 1;
    poke8(out + n, peek8(px + i * 4 + 1)); n += 1;
    poke8(out + n, peek8(px + i * 4 + 2)); n += 1;
    i += 1;
  }
  WriteFile("@@OUT@@"c, out as pchar, n);
  PrintStr("ok "c); PrintInt(w); PrintStr("x"c); PrintInt(h); PrintStr("\n"c);
  return 0;
}
EOF

# dekodiert $1.jpg nach $1.raw (RGB); rc 0 wenn das Programm "ok " meldet
dekodiere() {
  local n="$1"
  sed "s|@@IN@@|$TMP/$n.jpg|; s|@@OUT@@|$TMP/$n.raw|" "$TMP/dec.vorlage" > "$TMP/d_$n.lyx"
  (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/d_$n.lyx" -o "$TMP/d_$n") >"$TMP/d_$n.log" 2>&1 || return 2
  (ulimit -v 4000000; timeout 120 "$TMP/d_$n") > "$TMP/d_$n.out" 2>&1
  grep -q "^ok " "$TMP/d_$n.out"
}

# Teil 1: progressiv == Baseline, byteweise
for n in a420 a444 aodd a422 agrau; do
  if ! dekodiere "${n}_b"; then nok "$n: Baseline dekodiert" "$(head -1 "$TMP/d_${n}_b.out")"; continue; fi
  if ! dekodiere "${n}_p"; then nok "$n: progressiv dekodiert" "$(head -1 "$TMP/d_${n}_p.out" "$TMP/d_${n}_p.log" | head -2)"; continue; fi
  if cmp -s "$TMP/${n}_b.raw" "$TMP/${n}_p.raw"; then
    ok "$n: progressiv == Baseline, byteweise ($(stat -c %s "$TMP/${n}_p.raw") Byte)"
  else
    nok "$n: progressiv == Baseline" "$(cmp "$TMP/${n}_b.raw" "$TMP/${n}_p.raw" 2>&1 | head -1)"
  fi
done

# Teil 2: gegen Pillow, mit Restart-Intervall (ImageMagick)
vergleich() {   # $1 Name  $2 Grenze
  python3 -I - "$TMP/$1.raw" "$TMP/$1.jpg" "$2" <<'PYEOF'
import sys
from PIL import Image
b = Image.open(sys.argv[2]).convert('RGB')
a = open(sys.argv[1], 'rb').read()
p = b.tobytes()
if len(a) != len(p):
    print("LEN"); raise SystemExit
d = max(abs(x-y) for x, y in zip(a, p))
print("%d" % d)
PYEOF
}
if command -v convert >/dev/null 2>&1; then
  for spec in "s444:4" "sgrau:2"; do
    n="${spec%%:*}"; gr="${spec##*:}"
    convert "$TMP/$n.jpg" -interlace Plane -define jpeg:restart-interval=2 "$TMP/r_$n.jpg" 2>/dev/null
    if ! python3 -I -c "import sys; d=open('$TMP/r_$n.jpg','rb').read(); sys.exit(0 if (b'\xff\xdd' in d and b'\xff\xc2' in d and b'\xff\xd0' in d) else 1)"; then
      echo "SKIP $n: ImageMagick erzeugt kein progressives JPEG mit Restart-Marken"; continue
    fi
    if ! dekodiere "r_$n"; then nok "r_$n: progressiv mit Restart dekodiert" "$(head -1 "$TMP/d_r_$n.out")"; continue; fi
    m="$(vergleich "r_$n" "$gr")"
    if [ -n "$m" ] && [ "$m" -le "$gr" ] 2>/dev/null; then ok "r_$n: progressiv mit Restart-Intervall gegen Pillow (max $m <= $gr)"
    else nok "r_$n: gegen Pillow" "max $m > $gr"; fi
  done
else
  echo "SKIP ImageMagick fehlt: kein Restart-Test"
fi

# Gegenseite: abgeschnitten -> abgewiesen, kein Absturz
head -c 1000 "$TMP/a444_p.jpg" > "$TMP/abg.jpg"
dekodiere abg; rc=$?
if [ "$rc" -ne 0 ] && grep -q "DECODE-FEHLER" "$TMP/d_abg.out"; then ok "abgeschnittene progressive Datei wird abgewiesen (kein Absturz)"
else nok "abgeschnittene progressive Datei" "rc=$rc $(head -1 "$TMP/d_abg.out")"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
