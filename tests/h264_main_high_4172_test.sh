#!/usr/bin/env bash
# tests/h264_main_high_4172_test.sh -- #4172: std.codec.h264_dec dekodiert
# Main und High progressiv (CABAC, B-Slices, Direktmodus raeumlich und
# zeitlich, gewichtete Praediktion, 8x8-Transformation, Skalierungsmatrizen,
# 4:0:0) bitgleich zu FFmpeg.
#
# 1. Eingecheckte x264-Stroeme: Pruefsumme der Ausgabe gegen FFmpeg
#    (tests/data/h264/mh.sha256, ohne ffmpeg aussagekraeftig).
# 2. Mit ffmpeg: frisch erzeugte Stroeme Byte fuer Byte gegen dessen Dekoder.
# 3. Verfaelschte und gekuerzte Eingaben.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -f "$TMP"/*; rmdir "$TMP"' EXIT   # nur flache Dateien
DATA="$ROOT/tests/data/h264"
FEHL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FEHL=1; }
lauf() { ( ulimit -v 2000000; ulimit -c 0; timeout "${H264_FRIST:-120}" "$@" ); }

cp "$ROOT/tests/lib/h264_dec.lyx.in" "$TMP/h264_dec.lyx"
( cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/h264_dec.lyx" -o "$TMP/h264_dec" ) > "$TMP/bau.log" 2>&1 \
  || { echo "FAIL Uebersetzung h264_dec"; tail -20 "$TMP/bau.log"; exit 1; }
DEC="$TMP/h264_dec"

while read -r name soll; do
  lauf "$DEC" y "$DATA/$name.264" > "$TMP/$name.yuv"; rc=$?
  if [ $rc = 0 ] && [ "$(sha256sum < "$TMP/$name.yuv" | cut -d' ' -f1)" = "$soll" ]; then
    ok "$name: $(stat -c %s "$TMP/$name.yuv") Byte wie FFmpeg"
  else
    nok "$name weicht ab (rc=$rc)"
  fi
done < "$DATA/mh.sha256"

ENC="$(command -v ffmpeg >/dev/null 2>&1 && ffmpeg -hide_banner -encoders 2>/dev/null)"
if [[ "$ENC" == *" libx264 "* ]]; then
  gleich() { # name quelle bilder pixfmt optionen...
    local n=$1 q=$2 z=$3 p=$4; shift 4
    ffmpeg -v error -y -f lavfi -i "$q" -frames:v "$z" -pix_fmt "$p" -c:v libx264 "$@" -f h264 "$TMP/$n.264" \
      && ffmpeg -v error -y -i "$TMP/$n.264" -fps_mode passthrough -f rawvideo "$TMP/$n.ref" \
      || { nok "Erzeugung $n"; return; }
    lauf "$DEC" y "$TMP/$n.264" > "$TMP/$n.out" && [ -s "$TMP/$n.ref" ] && cmp -s "$TMP/$n.ref" "$TMP/$n.out" \
      && ok "ffmpeg $n" || nok "ffmpeg $n"
    rm -f "$TMP/$n.ref" "$TMP/$n.out"
  }
  T="testsrc2=size=176x144:rate=25"
  M="mandelbrot=size=160x128:rate=25"
  N="nullsrc=size=80x64:rate=25,geq=random(1)*255:random(2)*255:random(3)*255"
  gleich cabac_i     "$M" 4  yuv420p -profile:v main -bf 0 -x264-params weightp=0:keyint=1
  gleich cabac_ip    "$M" 20 yuv420p -profile:v main -bf 0 -x264-params weightp=0:ref=4
  gleich cabac_noise "$N" 6  yuv420p -profile:v main -bf 0 -qp 4 -x264-params weightp=0:partitions=all
  gleich b_cavlc     "$M" 20 yuv420p -profile:v main -coder 0 -bf 3 -x264-params weightp=0:weightb=0:direct=spatial:b-pyramid=0
  gleich b_spatial   "$M" 30 yuv420p -profile:v main -bf 3 -x264-params weightp=0:weightb=0:direct=spatial
  gleich b_temporal  "$M" 30 yuv420p -profile:v main -bf 3 -x264-params weightp=0:weightb=0:direct=temporal:ref=4
  gleich w_explizit  "$T,fade=in:0:20" 30 yuv420p -profile:v main -bf 0 -x264-params weightp=2
  gleich w_implizit  "$M,fade=in:0:20" 30 yuv420p -profile:v main -bf 3 -x264-params weightp=2:weightb=1
  gleich t8_cavlc    "$M" 20 yuv420p -profile:v high -coder 0 -bf 0 -x264-params 8x8dct=1:weightp=0
  gleich t8_cabac    "$M" 30 yuv420p -profile:v high -bf 3 -x264-params 8x8dct=1
  gleich t8_noise    "$N" 6  yuv420p -profile:v high -qp 8 -x264-params 8x8dct=1:partitions=all
  gleich cqm         "$M" 20 yuv420p -profile:v high -x264-params cqm=jvt
  gleich grau        "$M" 10 gray    -profile:v high
  gleich vorgabe     "$T" 40 yuv420p
  gleich hd          "testsrc2=size=1280x720:rate=25" 25 yuv420p
else
  echo "SKIP ffmpeg mit libx264 fehlt -- Vergleich gegen den FFmpeg-Dekoder NICHT gemessen"
fi

for name in mh_spatial mh_cqm; do
  if H264_FRIST=600 lauf "$DEC" m "$DATA/$name.264" > "$TMP/mut.log" && grep -q '^DONE ' "$TMP/mut.log"; then
    ok "Mutation $name: $(cat "$TMP/mut.log")"
  else
    nok "Mutation $name"; tail -3 "$TMP/mut.log"
  fi
done

[ "$FEHL" = 0 ]
