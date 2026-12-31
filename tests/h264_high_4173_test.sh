#!/usr/bin/env bash
# tests/h264_high_4173_test.sh -- #4173: std.codec.h264_dec dekodiert hoehere
# Bittiefen (High 10) und 4:2:2/4:4:4
# samt verlustfreiem Modus bitgleich zu FFmpeg.
#
# 1. Eingecheckte x264-Stroeme: Pruefsumme der Ausgabe gegen FFmpeg
#    (tests/data/h264/hi.sha256, ohne ffmpeg aussagekraeftig).
# 2. Mit ffmpeg: frisch erzeugte Stroeme Byte fuer Byte gegen dessen Dekoder.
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
done < "$DATA/hi.sha256"

# zwei Dekoder verschiedenen Formats, NAL fuer NAL verschraenkt
for paar in "mh_gray hi444_10" "hi444_10 mh_gray" "mh_gray hi422_10"; do
  set -- $paar
  lauf "$DEC" y "$DATA/$1.264" > "$TMP/solo.yuv"
  lauf "$DEC" 2 "$DATA/$1.264" "$DATA/$2.264" > "$TMP/paar.yuv" && [ -s "$TMP/paar.yuv" ] \
    && cmp -s "$TMP/solo.yuv" "$TMP/paar.yuv" && ok "verschraenkt $1 neben $2" || nok "verschraenkt $1 neben $2"
done

for name in hi10_inter hi422_inter hi444_10 hi444_lossless; do
  if H264_FRIST=600 lauf "$DEC" m "$DATA/$name.264" > "$TMP/mut.log" && grep -q '^DONE ' "$TMP/mut.log"; then
    ok "Mutation $name: $(cat "$TMP/mut.log")"
  else
    nok "Mutation $name"; tail -3 "$TMP/mut.log"
  fi
done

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
  N="nullsrc=size=80x64:rate=25,format=yuv420p10le,geq=random(1)*1023:random(2)*1023:random(3)*1023"
  P=yuv420p10le
  gleich d10_i      "$M" 4  $P -profile:v high10 -x264-params keyint=1:weightp=0
  gleich d10_ip     "$M" 20 $P -profile:v high10 -bf 0 -x264-params ref=4:weightp=0
  gleich d10_cavlc  "$M" 20 $P -profile:v high10 -coder 0 -x264-params 8x8dct=1
  gleich d10_b      "$M" 30 $P -profile:v high10 -bf 3 -x264-params direct=temporal:weightp=0
  gleich d10_wp     "$T,fade=in:0:20" 30 $P -profile:v high10 -x264-params weightp=2:weightb=1
  gleich d10_noise  "$N" 6  $P -profile:v high10 -qp 4 -x264-params partitions=all
  gleich d10_noise1 "$N" 4  $P -profile:v high10 -qp 1 -x264-params partitions=all
  gleich d10_qpmax  "$N" 6  $P -profile:v high10 -qp 63
  gleich d10_gray   "$M" 8  gray10le -profile:v high10
  gleich d10_cqm    "$M" 10 $P -profile:v high10 -x264-params cqm=jvt
  gleich d10_def    "$T" 30 $P -profile:v high10
  N="nullsrc=size=80x64:rate=25,format=yuv422p,geq=random(1)*255:random(2)*255:random(3)*255"
  P=yuv422p; H="-profile:v high422"
  gleich c_i        "$M" 4  $P $H -x264-params keyint=1:8x8dct=0
  gleich c_i_cavlc  "$M" 4  $P $H -coder 0 -x264-params keyint=1:8x8dct=0
  gleich c_i8       "$M" 4  $P $H -x264-params keyint=1
  gleich c_ip       "$M" 20 $P $H -bf 0 -x264-params ref=4:weightp=0:8x8dct=0
  gleich c_b        "$M" 30 $P $H -bf 3 -x264-params direct=temporal:weightp=0
  gleich c_cavlc    "$M" 20 $P $H -coder 0
  gleich c_wp       "$T,fade=in:0:20" 30 $P $H -x264-params weightp=2:weightb=1
  gleich c_noise    "$N" 6  $P $H -qp 4 -x264-params partitions=all
  gleich c_noise2   "$N" 6  $P $H -qp 30 -x264-params partitions=all
  gleich c_noisec   "$N" 6  $P $H -qp 8 -coder 0 -x264-params partitions=all
  gleich c_def      "$T" 30 $P $H
  gleich c_10       "$M" 20 yuv422p10le $H
  gleich c_10c      "$T" 20 yuv422p10le $H -coder 0
  gleich c_cqm      "$M" 10 $P $H -x264-params cqm=jvt
  N="nullsrc=size=80x64:rate=25,format=yuv444p,geq=random(1)*255:random(2)*255:random(3)*255"
  P=yuv444p; H="-profile:v high444"
  gleich f_i        "$M" 4  $P $H -x264-params keyint=1:8x8dct=0
  gleich f_i_cavlc  "$M" 4  $P $H -coder 0 -x264-params keyint=1:8x8dct=0
  gleich f_i8       "$M" 4  $P $H -x264-params keyint=1
  gleich f_i8_cavlc "$M" 4  $P $H -coder 0 -x264-params keyint=1
  gleich f_ip       "$M" 20 $P $H -bf 0 -x264-params ref=4:weightp=0:8x8dct=0
  gleich f_b        "$M" 30 $P $H -bf 3 -x264-params direct=temporal:weightp=0
  gleich f_cavlc    "$M" 20 $P $H -coder 0
  gleich f_wp       "$T,fade=in:0:20" 30 $P $H -x264-params weightp=2:weightb=1
  gleich f_noise    "$N" 6  $P $H -qp 4 -x264-params partitions=all
  gleich f_noise2   "$N" 6  $P $H -qp 30 -x264-params partitions=all
  gleich f_noisec   "$N" 6  $P $H -qp 8 -coder 0 -x264-params partitions=all
  gleich f_noise1   "$N" 3  $P $H -qp 1
  gleich f_def      "$T" 30 $P $H
  gleich f_10       "$M" 20 yuv444p10le $H
  gleich f_10c      "$T" 20 yuv444p10le $H -coder 0
  gleich f_cqm      "$M" 10 $P $H -x264-params cqm=jvt
  gleich f_cr       "$M" 10 $P $H -x264-params chroma-qp-offset=6
  # verlustfrei (qpprime_y_zero_transform_bypass_flag)
  for p in yuv420p yuv422p yuv444p yuv420p10le gray; do
    gleich l_${p}_i  "$M" 4  $p -qp 0 -x264-params keyint=1
    gleich l_${p}_i4 "$M" 4  $p -qp 0 -x264-params keyint=1:8x8dct=0
    gleich l_${p}_p  "$M" 12 $p -qp 0
    gleich l_${p}_v  "$M" 8  $p -qp 0 -coder 0
  done
else
  echo "SKIP ffmpeg mit libx264 fehlt -- Vergleich gegen den FFmpeg-Dekoder NICHT gemessen"
fi

[ "$FEHL" = 0 ]
