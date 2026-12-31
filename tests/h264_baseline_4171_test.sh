#!/usr/bin/env bash
# tests/h264_baseline_4171_test.sh -- #4171: std.codec.h264_dec dekodiert
# Constrained Baseline bitgleich zu FFmpeg.
#
# 1. Eingecheckte Stroeme (x264) und die aus tests/lib/h264_gen.lyx.in gebauten
#    (I_PCM, MMCO, Langzeitreferenzen, POC-Typ 1/2): Pruefsumme der Ausgabe
#    gegen FFmpeg, abgelegt in tests/data/h264/cb.sha256 (ohne ffmpeg
#    aussagekraeftig).
# 2. Mit ffmpeg: frisch erzeugte Stroeme Byte fuer Byte gegen dessen Dekoder.
# 3. Nicht Unterstuetztes und beschaedigte Stroeme: Fehler, kein falsches Bild.
# 4. Verfaelschte und gekuerzte Eingaben, Eingabe vor einer Sperrseite.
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
summe() { sha256sum < "$1" | cut -d' ' -f1; }

for p in h264_dec h264_gen; do
  cp "$ROOT/tests/lib/$p.lyx.in" "$TMP/$p.lyx"
  ( cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/$p.lyx" -o "$TMP/$p" ) > "$TMP/bau.log" 2>&1 \
    || { echo "FAIL Uebersetzung $p"; tail -20 "$TMP/bau.log"; exit 1; }
done
DEC="$TMP/h264_dec"
for s in a b c; do lauf "$TMP/h264_gen" $s "$TMP/syn_$s.264" || nok "Erzeugung syn_$s"; done

while read -r name soll; do
  f="$DATA/$name.264"; [ -f "$f" ] || f="$TMP/$name.264"
  lauf "$DEC" y "$f" > "$TMP/$name.yuv"; rc=$?
  if [ $rc = 0 ] && [ "$(summe "$TMP/$name.yuv")" = "$soll" ]; then
    ok "$name: $(stat -c %s "$TMP/$name.yuv") Byte wie FFmpeg"
  else
    nok "$name weicht ab (rc=$rc)"
  fi
done < "$DATA/cb.sha256"

for s in syn_a syn_c cb_slices; do
  f="$DATA/$s.264"; [ -f "$f" ] || f="$TMP/$s.264"
  lauf "$DEC" l "$f" > "$TMP/l.yuv" && cmp -s "$TMP/l.yuv" "$TMP/$s.yuv" \
    && ok "$s: gleiche Bilder, wenn erst bei H264_E_AGAIN geholt wird" || nok "$s: Abholen bei H264_E_AGAIN"
done
lauf "$DEC" p "$TMP/syn_a.264" | cmp -s - "$DATA/cb_syn_a.pts" \
  && ok "pts folgt dem Bild in Ausgabereihenfolge" || nok "pts/POC-Reihenfolge"
lauf "$DEC" y "$DATA/base.264" > "$TMP/base.yuv" \
  && lauf "$DEC" a "$DATA/base.264" "$DATA/base.avcc" > "$TMP/avcc.yuv" \
  && [ -s "$TMP/avcc.yuv" ] && cmp -s "$TMP/base.yuv" "$TMP/avcc.yuv" \
  && ok "Parametersaetze allein aus avcC" || nok "avcC"

# Exit-Code des Treibers = -Fehler: 1 beschaedigt, 2 nicht unterstuetzt
fehler() { # name strom erwartet hoechstbilder bytes_je_bild
  lauf "$DEC" y "$2" > "$TMP/e.yuv"; local rc=$? n
  n=$(( $(stat -c %s "$TMP/e.yuv") / $5 ))
  [ $rc = "$3" ] && [ $n -le "$4" ] && ok "$1: Fehler -$rc, $n Bilder" || nok "$1: rc=$rc, $n Bilder"
}
# cb_slices.264 hat vier Slices je Bild: eine herausnehmen oder abschneiden.
schnitt() { # ziel ausdruck: i = laufende Nummer der Slice, s = ist eine Slice
  LC_ALL=C awk -v RS='\0\0\1' -v ORS='' '
    BEGIN { for (k = 1; k < 256; k++) zeichen = zeichen sprintf("%c", k) }
    NR > 1 { t = index(zeichen, substr($0, 1, 1)) % 32; s = (t == 1 || t == 5); if (s) i++
             if ('"$2"') printf "%c%c%c%s", 0, 0, 1, $0 }' "$DATA/cb_slices.264" > "$1"
}
schnitt "$TMP/noidr.264" 'i == 0 || i > 4'
schnitt "$TMP/lost.264"  '!(s && i == 10)'
schnitt "$TMP/tail.264"  'i < 7'
fehler "Start ohne IDR"       "$TMP/noidr.264" 1 0 38016
fehler "fehlende Slice"       "$TMP/lost.264"  1 2 38016
fehler "abgeschnittenes Bild" "$TMP/tail.264"  1 1 38016
for n in lost tail; do
  lauf "$DEC" y "$TMP/$n.264" > "$TMP/e.yuv"
  [ -s "$TMP/e.yuv" ] && cmp -s -n "$(stat -c %s "$TMP/e.yuv")" "$TMP/e.yuv" "$TMP/cb_slices.yuv" \
    && ok "$n: ausgegebene Bilder stimmen" || nok "$n: falsches Bild ausgegeben"
done

# Luecke in frame_num: die eingefuegten Bilder werden weder ausgegeben noch
# duerfen ihre Abtastwerte benutzt werden
for s in d e h; do lauf "$TMP/h264_gen" $s "$TMP/gap_$s.264" || nok "Erzeugung gap_$s"; done
lauf "$DEC" y "$TMP/gap_e.264" > "$TMP/gap_e.yuv"; re=$?
lauf "$DEC" y "$TMP/gap_d.264" > "$TMP/gap_d.yuv"; rd=$?
[ $re = 0 ] && [ $rd = 0 ] && ! cmp -s "$TMP/gap_d.264" "$TMP/gap_e.264" \
  && [ "$(stat -c %s "$TMP/gap_d.yuv")" = 23040 ] && cmp -s "$TMP/gap_d.yuv" "$TMP/gap_e.yuv" \
  && ok "Luecke in frame_num: fuenf Bilder wie ohne Luecke" || nok "Luecke (rc=$rd/$re)"
fehler "Verweis in die Luecke" "$TMP/gap_h.264" 1 2 4608

ENC="$(command -v ffmpeg >/dev/null 2>&1 && ffmpeg -hide_banner -encoders 2>/dev/null)"
if [[ "$ENC" == *" libx264 "* ]]; then
  kodiere() { # name quelle bilder pixfmt optionen...
    local n=$1 q=$2 z=$3 p=$4; shift 4
    ffmpeg -v error -y -f lavfi -i "$q" -frames:v "$z" -pix_fmt "$p" -c:v libx264 "$@" -f h264 "$TMP/$n.264"
  }
  gleich() { # name quelle bilder x264-parameter...
    local n=$1 q=$2 z=$3; shift 3
    kodiere "$n" "$q" "$z" yuv420p -profile:v baseline "$@" || { nok "Erzeugung $n"; return; }
    ffmpeg -v error -y -i "$TMP/$n.264" -fps_mode passthrough -f rawvideo "$TMP/$n.ref"
    lauf "$DEC" y "$TMP/$n.264" > "$TMP/$n.out" && [ -s "$TMP/$n.ref" ] && cmp -s "$TMP/$n.ref" "$TMP/$n.out" \
      && ok "ffmpeg $n" || nok "ffmpeg $n"
  }
  T="testsrc2=size=176x144:rate=25"
  M="mandelbrot=size=160x128:rate=25"
  N="nullsrc=size=80x64:rate=25,geq=random(1)*255:random(2)*255:random(3)*255"
  gleich vorgabe  "$T" 30
  gleich suche    "$M" 30 -x264-params ref=5:partitions=all:me=umh:subme=9
  gleich rauschen "$N" 6 -qp 4 -x264-params partitions=all
  gleich qp51     "$N" 6 -qp 51
  gleich ref16    "$M" 40 -x264-params ref=16:subme=8
  gleich refresh  "$M" 30 -x264-params intra-refresh=1:keyint=10
  gleich gop      "$T" 30 -g 7 -keyint_min 7
  gleich filter1  "$M" 12 -x264-params deblock=6,-6
  gleich filter2  "$M" 12 -x264-params deblock=-6,6
  gleich chromaqp "$M" 12 -x264-params chroma-qp-offset=12
  gleich ohne     "$T" 8 -x264-params no-deblock=1
  gleich groesse  "$M" 12 -x264-params slice-max-size=200:ref=4
  gleich hd       "testsrc2=size=1280x720:rate=25" 25
  abweisen() { # name pixfmt quelle optionen...
    local n=$1 p=$2 q=$3; shift 3
    kodiere "$n" "$q" 8 "$p" "$@" || { nok "Erzeugung $n"; return; }
    lauf "$DEC" y "$TMP/$n.264" > /dev/null; local rc=$?
    [ $rc = 2 ] && ok "$n: nicht unterstuetzt" || nok "$n: rc=$rc"
  }
  K="testsrc2=size=64x48:rate=25"
  abweisen mbaff  yuv420p "$K" -profile:v main -coder 0 -bf 0 -x264-params interlaced=1
else
  echo "SKIP ffmpeg mit libx264 fehlt -- Vergleich gegen den FFmpeg-Dekoder NICHT gemessen"
fi

for s in syn_c cb_slices; do
  f="$DATA/$s.264"; [ -f "$f" ] || f="$TMP/$s.264"
  if H264_FRIST=600 lauf "$DEC" m "$f" > "$TMP/mut.log" && grep -q '^DONE ' "$TMP/mut.log"; then
    ok "Mutation $s: $(cat "$TMP/mut.log")"
  else
    nok "Mutation $s"; tail -3 "$TMP/mut.log"
  fi
done

[ "$FEHL" = 0 ]
