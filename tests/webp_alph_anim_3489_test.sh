#!/usr/bin/env bash
# tests/webp_alph_anim_3489_test.sh -- #3489: VP8X mit ALPH (roh und VP8L, alle
# vier Filter) und Animation (ANIM/ANMF: Versatz, Blend, Dispose, Teilalpha).
# Gemessen wird je Bild: Masse, Dauer und FNV-1a ueber die Pixel. Sollwerte in
# tests/data/webp_anim_3489/erwartet.txt stammen aus libwebp (ueber Pillow 12.1).
# Gegenseite: kaputte Abschnitte liefern rc 0 und keine Pixel.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
ulimit -c 0
D="$ROOT/tests/data/webp_anim_3489"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/w.lyx" <<'LYXEOF'
import std.io;
import std.image.core;
import std.image.webp;
import std.alloc;
import std.fs;
fn main(argc: int64, argv: int64): int64 {
  var out: int64 := alloc(8);
  var i: int64 := 1;
  while (i < argc) {
    var path: pchar := peek64(argv + i * 8) as pchar;
    var n: int64 := FileSize(path as int64);
    var buf: int64 := alloc(n + 1);
    ReadFile(path, buf as pchar, n);
    var fc: int64 := WebpGetFrameCount(buf, n);
    PrintInt(fc);
    var f: int64 := 0;
    while (f == 0 || f < fc) {
      var img: int64 := GrfImageLeer();
      var rc: int64 := WebpDecodeFrame(buf, n, f, img);
      PrintStr(" | "); PrintInt(rc); PrintStr(" "); PrintInt(peek64(img + GRF_OFF_WIDTH)); PrintStr(" "); PrintInt(peek64(img + GRF_OFF_HEIGHT));
      PrintStr(" "); PrintInt(WebpGetFrameDuration(buf, n, f));
      var px: int64 := peek64(img + GRF_OFF_PIXELS);
      var h: int64 := 0;
      if (px != 0) {
        h := 2166136261;
        var k: int64 := 0; var l: int64 := peek64(img + GRF_OFF_PIXLEN);
        while (k < l) { h := ((h ^ (peek8(px + k) & 255)) * 16777619) & 0xFFFFFFFF; k += 1; }
        free(px, l);
      }
      PrintStr(" "); PrintInt(h);
      f += 1;
    }
    PrintLn("");
    free(buf, n + 1);
    i += 1;
  }
  return 0;
}
LYXEOF
"$LYXC" --std-path="$ROOT" "$TMP/w.lyx" -o "$TMP/w" > "$TMP/c.log" 2>&1 \
  || { nok "Probe uebersetzt nicht" "$(grep -m1 -i 'error' "$TMP/c.log")"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }
lauf() { (ulimit -v 4000000; timeout 60 "$TMP/w" "$1" 2>&1); }

while read -r n erwartet; do
  got="$(lauf "$D/$n")"
  [ "$got" = "$erwartet" ] && ok "$n" || nok "$n" "erwartet '$erwartet', bekommen '$got'"
done < "$D/erwartet.txt"

# Kaputte Abschnitte: ein Byte an fester Stelle hinter der Kennung aendern.
kaputt() { # name, datei, kennung, versatz ab Kennung, neues Byte (oktal)
  local at; at="$(grep -abo "$3" "$D/$2" | head -1 | cut -d: -f1)"
  cp "$D/$2" "$TMP/k.webp"
  printf "\\$5" | dd of="$TMP/k.webp" bs=1 seek=$((at + $4)) conv=notrunc 2>/dev/null
  local got; got="$(lauf "$TMP/k.webp")"
  case "$got" in
    *"| 0 "*" 0") ok "$1: abgelehnt" ;;
    *) nok "$1" "bekommen '$got'" ;;
  esac
}
kaputt "ALPH reservierte Bits"          alph_f0_c0.webp ALPH 8  300
kaputt "ALPH unbekannte Kompression"    alph_f0_c0.webp ALPH 8  002
kaputt "ALPH roh, Laenge zu kurz"       alph_f0_c0.webp ALPH 4  005
kaputt "ANMF groesser als die Leinwand" anim_3.webp     ANMF 14 377

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
