#!/usr/bin/env bash
# tests/png_crc_2794_test.sh — #2794: PngEncode schrieb alle CRC-Felder als 0.
#
# Jede so erzeugte Datei war fuer fremde Leser UNGUELTIG. Gemessen an einem
# 4x3-Bild (119 Byte), das PngEncode erzeugt hatte:
#
#     identify: IHDR: CRC error `a.png'
#     PIL:      UnidentifiedImageError: cannot identify image file
#
# Unentdeckt blieb das jahrelang, weil der eigene Decoder keine CRC prueft: ein
# Rundlauf Encode -> Decode ueber diese Bibliothek ist gruen, obwohl die Datei
# draussen unbrauchbar ist. Das ist die Klasse "eine Invariante allein ist
# blind" -- "die Datei entsteht und ist wieder lesbar" sagt nichts darueber, ob
# sie dem Format entspricht.
#
# DESHALB WIRD HIER NACH AUSSEN GEMESSEN, mit zwei unabhaengigen Lesern
# (ImageMagick und PIL) und nicht mit PngDecode. Und zwar in drei Stufen:
#
#   1. Nimmt ein fremder Leser die Datei an und nennt die richtigen Masse?
#   2. Stimmen die PIXEL mit dem ueberein, was das Programm geschrieben hat?
#      Ohne diese Stufe waere der Test auch von einer gueltigen, aber leeren
#      oder falsch gefuellten Datei erfuellt.
#   3. Gegenprobe: ein verfaelschtes CRC-Byte muss WIEDER abgewiesen werden.
#      Sonst prueft der Test nur, dass irgendeine Datei entsteht -- und waere
#      von der alten Fassung mit CRC 0 ebenfalls bestanden, sobald ein Leser
#      nachsichtig ist.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ulimit -c 0 2>/dev/null
ok() { PASS=$((PASS+1)); echo "PASS $1"; }
no() { FAIL=$((FAIL+1)); echo "FAIL $1: $2"; }

hat_identify=0; command -v identify >/dev/null 2>&1 && hat_identify=1
hat_pil=0; python3 -c "import PIL" >/dev/null 2>&1 && hat_pil=1
if [ "$hat_identify" -eq 0 ] && [ "$hat_pil" -eq 0 ]; then
  echo "SKIP: weder ImageMagick noch PIL — ohne fremden Leser misst der Test nichts"
  echo "--- 0 PASS, 0 FAIL"
  exit 0
fi

# 4x3 RGBA, Bytewert i*7 — eine Folge, die sich wiedererkennen laesst und in
# keinem Kanal konstant ist.
cat > "$TMP/e.lyx" <<'LYX'
import std.io;
import std.fs;
import std.image.core;
import std.image.png;
fn main(): int64 {
  var img: int64 := GrfImageAlloc(4, 3);
  if (img == 0) { PrintLn("kein bild"); return 1; }
  var px: int64 := peek64(img + GRF_OFF_PIXELS);
  var i: int64 := 0;
  while (i < 4 * 3 * 4) { poke8(px + i, (i * 7) & 0xFF); i := i + 1; }
  var out: int64 := alloc(65536);
  var n: int64 := PngEncode(img, out, 65536);
  PrintStr("png="c); PrintInt(n); PrintLn(""c);
  if (n <= 0) { return 2; }
  if (WriteFile("a.png"c, out as pchar, n) <= 0) { PrintLn("nicht geschrieben"); return 3; }
  return 0;
}
LYX
if ! ( cd "$TMP" && timeout 600 "$LYXC" --std-path="$ROOT" e.lyx -o e ) > "$TMP/b.log" 2>&1; then
  no "uebersetzt" "$(grep -im1 error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
if ! ( cd "$TMP" && ulimit -v 4000000; timeout 120 ./e ) > "$TMP/l.log" 2>&1; then
  no "laeuft" "$(tail -1 "$TMP/l.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
if [ ! -s "$TMP/a.png" ]; then
  no "Datei" "a.png ist nicht entstanden"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "PngEncode erzeugt eine Datei ($(wc -c < "$TMP/a.png") Byte)"

# ── 1) Nimmt ein fremder Leser sie an?
if [ "$hat_identify" -eq 1 ]; then
  aus="$( identify "$TMP/a.png" 2>&1 )"
  if printf '%s' "$aus" | grep -q "CRC error"; then
    no "identify" "weist die Datei ab: $(printf '%s' "$aus" | head -c 90)"
  elif printf '%s' "$aus" | grep -qE "PNG 4x3"; then
    ok "identify nimmt sie an und nennt 4x3"
  else
    no "identify" "unerwartete Ausgabe: $(printf '%s' "$aus" | head -c 90)"
  fi
fi

# ── 2) Stimmen die PIXEL?
if [ "$hat_pil" -eq 1 ]; then
  erg="$( python3 - "$TMP/a.png" <<'PY'
import sys
from PIL import Image
try:
    im = Image.open(sys.argv[1]); im.load()
except Exception as e:
    print("ABGEWIESEN %s: %s" % (type(e).__name__, e)); raise SystemExit(0)
if im.size != (4, 3) or im.mode != "RGBA":
    print("MASSE %s %s" % (im.size, im.mode)); raise SystemExit(0)
soll = [(i * 7) & 0xFF for i in range(4 * 3 * 4)]
ist = [k for px in im.convert("RGBA").tobytes() for k in (px,)] if False else list(im.tobytes())
print("OK" if ist == soll else "PIXEL erste Abweichung bei %d" %
      next((i for i, (a, b) in enumerate(zip(ist, soll)) if a != b), -1))
PY
)"
  case "$erg" in
    OK) ok "PIL liest sie und die Pixel stimmen (48 Byte RGBA)" ;;
    *)  no "PIL" "$erg" ;;
  esac
fi

# ── 3) Gegenprobe: verfaelschtes CRC muss abgewiesen werden
if [ "$hat_identify" -eq 1 ]; then
  python3 - "$TMP/a.png" "$TMP/kaputt.png" <<'PY'
import sys
d = bytearray(open(sys.argv[1], "rb").read())
# Byte 29 liegt im CRC-Feld des IHDR (8 Signatur + 4 Laenge + 4 Typ + 13 Daten
# = 29..32). Gekippt wird genau eines, damit sonst alles gueltig bleibt.
d[29] ^= 0xFF
open(sys.argv[2], "wb").write(bytes(d))
PY
  if identify "$TMP/kaputt.png" 2>&1 | grep -q "CRC error"; then
    ok "Gegenprobe: ein gekipptes CRC-Byte wird abgewiesen"
  else
    no "Gegenprobe" "identify nimmt eine Datei mit falschem CRC an — dann belegt Stufe 1 nichts"
  fi
fi

# ── 4) Der eigene Decoder liest sie weiter
cat > "$TMP/r.lyx" <<'LYX'
import std.io;
import std.image.core;
import std.image.png;
fn main(): int64 {
  var img: int64 := GrfImageAlloc(1, 1);
  if (img == 0) { return 1; }
  if (PngDecodeFile("a.png"c as int64, 5, img) == 0) { PrintLn("nicht gelesen"); return 2; }
  PrintStr("masse="c); PrintInt(peek64(img + GRF_OFF_WIDTH));
  PrintStr("x"c); PrintInt(peek64(img + GRF_OFF_HEIGHT)); PrintLn(""c);
  return 0;
}
LYX
if ( cd "$TMP" && timeout 600 "$LYXC" --std-path="$ROOT" r.lyx -o r ) > "$TMP/rb.log" 2>&1; then
  raus="$( cd "$TMP" && ulimit -v 4000000; timeout 120 ./r 2>&1 )"
  if printf '%s' "$raus" | grep -q "masse=4x3"; then
    ok "PngDecode liest die Datei weiter (4x3)"
  else
    no "PngDecode" "erhalten: $(printf '%s' "$raus" | head -c 60)"
  fi
else
  no "Leseprogramm uebersetzt nicht" "$(grep -im1 error "$TMP/rb.log")"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: die erzeugten PNG tragen gueltige CRC und sind von fremden Lesern lesbar (#2794)"
