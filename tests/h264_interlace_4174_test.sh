#!/usr/bin/env bash
# tests/h264_interlace_4174_test.sh -- #4174: std.codec.h264_dec dekodiert
# Halbbilder (PAFF) und MBAFF bitgleich zu FFmpeg.
#
# Der PAFF-Strom kommt aus tests/lib/h264_gen.lyx.in (Modus p): x264 erzeugt
# keine Halbbilder. Die MBAFF-Stroeme (mbaff_*.264) sind x264 interlaced=1
# ueber testsrc2, Voll- und Halbbild-Makrobloecke gemischt. Die Pruefsumme in tests/data/h264/il.sha256 ist die der
# FFmpeg-Ausgabe; mit ffmpeg wird zusaetzlich frisch verglichen.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -f "$TMP"/*; rmdir "$TMP"' EXIT
DATA="$ROOT/tests/data/h264"
FEHL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FEHL=1; }
lauf() { ( ulimit -v 2000000; ulimit -c 0; timeout "${H264_FRIST:-120}" "$@" ); }
summe() { sha256sum < "$1" | cut -d' ' -f1; }

for p in h264_dec h264_gen; do
  cp "$ROOT/tests/lib/$p.lyx.in" "$TMP/$p.lyx"
  ( cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/$p.lyx" -o "$TMP/$p" ) > "$TMP/bau.log" 2>&1 \
    || { echo "FAIL Uebersetzung $p"; tail -20 "$TMP/bau.log"; exit 1; }
done

while read -r name modus soll; do
  f="$DATA/$name.264"
  if [ ! -f "$f" ]; then
    f="$TMP/$name.264"
    lauf "$TMP/h264_gen" "$modus" "$f" || nok "Erzeugung $name"
  fi
  lauf "$TMP/h264_dec" y "$f" > "$TMP/$name.yuv"; rc=$?
  if [ $rc = 0 ] && [ "$(summe "$TMP/$name.yuv")" = "$soll" ]; then
    ok "$name: $(stat -c %s "$TMP/$name.yuv") Byte wie FFmpeg"
  else
    nok "$name weicht ab (rc=$rc)"
  fi
  if command -v ffmpeg >/dev/null; then
    ffmpeg -nostdin -v error -y -i "$f" -fps_mode passthrough -f rawvideo "$TMP/$name.ref" \
      && cmp -s "$TMP/$name.ref" "$TMP/$name.yuv" && ok "$name: frisch gegen ffmpeg" || nok "$name: ffmpeg"
  else
    echo "SKIP $name: ffmpeg fehlt"
  fi
done < "$DATA/il.sha256"
# Gekuerzte und verfaelschte Stroeme: Fehler oder Bilder, kein Absturz
ab=0
for f in "$TMP/paff_syn.264" "$DATA"/mbaff_*.264; do
n=$(stat -c %s "$f")
for off in 40 1500 3100 3170 9000 20011 33333 60000; do
  head -c "$off" "$f" > "$TMP/m.264"
  lauf "$TMP/h264_dec" y "$TMP/m.264" > /dev/null 2>&1; [ $? -ge 124 ] && ab=1
  cp "$f" "$TMP/m.264"
  printf '\377\0\125' | dd of="$TMP/m.264" bs=1 seek=$((off % n)) conv=notrunc status=none
  lauf "$TMP/h264_dec" y "$TMP/m.264" > /dev/null 2>&1; [ $? -ge 124 ] && ab=1
done
done
[ $ab = 0 ] && ok "gekuerzte und verfaelschte Eingaben" || nok "Absturz bei beschaedigter Eingabe"
exit $FEHL
