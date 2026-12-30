#!/usr/bin/env bash
# tests/h264_header_4170_test.sh -- #4170: std.codec.h264 liest NAL, SPS, PPS
# und Slice-Kopf.
#
# 1. Eingecheckte Stroeme: jedes Syntaxelement und die abgelegten Werte gegen
#    tests/data/h264/*.expected (ohne ffmpeg aussagekraeftig).
#    syntax.264 baut tests/lib/h264_syn.lyx.in: Zweige, die libx264 nicht erzeugt.
# 2. Mit ffmpeg: Element fuer Element gegen den Bitstromfilter trace_headers,
#    auf frisch erzeugten Stroemen und auf syntax.264.
# 3. Jedes Byte verfaelscht und jede Kuerzung, Eingabe vor einer Sperrseite.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
DATA="$ROOT/tests/data/h264"
FEHL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FEHL=1; }
lauf() { ( ulimit -v 2000000; ulimit -c 0; timeout "${H264_FRIST:-60}" "$@" ); }

for p in h264_dump h264_syn; do
  cp "$ROOT/tests/lib/$p.lyx.in" "$TMP/$p.lyx"
  ( cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/$p.lyx" -o "$TMP/$p" ) > "$TMP/bau.log" 2>&1 \
    || { echo "FAIL Uebersetzung $p"; tail -20 "$TMP/bau.log"; exit 1; }
done

for f in base main inter syntax; do
  if lauf "$TMP/h264_dump" t "$DATA/$f.264" > "$TMP/$f.ist" && cmp -s "$TMP/$f.ist" "$DATA/$f.expected"; then
    ok "$f: $(wc -l < "$TMP/$f.ist") Zeilen wie erwartet"
  else
    nok "$f weicht ab"; diff "$DATA/$f.expected" "$TMP/$f.ist" | head -10
  fi
done
if lauf "$TMP/h264_dump" c "$DATA/base.avcc" > "$TMP/avcc.ist" && cmp -s "$TMP/avcc.ist" "$DATA/avcc.expected"; then
  ok "avcC, Laengenpraefix und jede Kuerzung"
else
  nok "avcC"; diff "$DATA/avcc.expected" "$TMP/avcc.ist" | head -10
fi
lauf "$TMP/h264_syn" "$TMP/syntax.264" && cmp -s "$TMP/syntax.264" "$DATA/syntax.264" \
  && ok "syntax.264 entspricht seinem Generator" || nok "syntax.264 passt nicht zu tests/lib/h264_syn.lyx.in"

# Fehlerwege: Slice ohne Parametersaetze, Datenpartitionierung, forbidden_zero_bit
fall() { # name bytes erwartet
  printf "$2" > "$TMP/f.264"
  local ist; ist="$(lauf "$TMP/h264_dump" t "$TMP/f.264" | grep -m1 '^NAL')"
  [ "$ist" = "NAL $3" ] && ok "$1: $ist" || nok "$1: '$ist' statt 'NAL $3'"
}
fall "Slice ohne PPS"          '\0\0\1\101\232\044\154'  -3
fall "Datenpartition"          '\0\0\1\102\200'          -2
fall "forbidden_zero_bit"      '\0\0\1\347\144\000'      -1
fall "abgeschnittene SPS"      '\0\0\1\147\144'          -1
fall "SEI wird uebergangen"    '\0\0\1\006\005\200'      0

# Vergleich gegen FFmpeg. forbidden_zero_bit, nal_ref_idc, nal_unit_type und die
# Fuellbits fuehrt der Treiber nicht; FFmpeg nennt ein Feld anders als die Norm.
vergleich() { # name strom
  ffmpeg -hide_banner -v trace -f h264 -i "$2" -c copy -bsf:v trace_headers -f null - 2>&1 | awk '
    /\] Packet: /{on=1} !on{next}
    !/^\[trace_headers/{next}
    { sub(/^\[[^]]*\] /,"") }
    /^Sequence Parameter Set$|^Picture Parameter Set$|^Slice Header$/{sec=1;next}
    /^[0-9]+ /{ if (sec) { n=$2; sub(/\[.*/,"",n)
        if (n=="gaps_in_frame_num_allowed_flag") n="gaps_in_frame_num_value_allowed_flag"
        if (n !~ /^(forbidden_zero_bit|nal_ref_idc|nal_unit_type|rbsp_stop_one_bit|rbsp_alignment_zero_bit|cabac_alignment_one_bit)$/) print n, $NF }
      next }
    { sec=0 }' > "$TMP/$1.ff"
  lauf "$TMP/h264_dump" t "$2" | grep -vE '^(NAL|=)' > "$TMP/$1.lyx"
  if [ "$(wc -l < "$TMP/$1.ff")" -gt 100 ] && cmp -s "$TMP/$1.ff" "$TMP/$1.lyx"; then
    ok "ffmpeg $1: $(wc -l < "$TMP/$1.ff") Elemente gleich"
  else
    nok "ffmpeg $1"; diff "$TMP/$1.ff" "$TMP/$1.lyx" | head -10
  fi
}
ENC="$(command -v ffmpeg >/dev/null 2>&1 && ffmpeg -hide_banner -encoders 2>/dev/null)"
if [[ "$ENC" == *" libx264 "* ]]; then
  SRC="testsrc2=size=64x48:rate=25"
  erzeuge() { # name quelle pixfmt bilder optionen...
    local n=$1 q=$2 p=$3 z=$4; shift 4
    ffmpeg -v error -y -f lavfi -i "$q" -frames:v "$z" -pix_fmt "$p" -c:v libx264 "$@" -f h264 "$TMP/$n.264" \
      && vergleich "$n" "$TMP/$n.264" || nok "Erzeugung $n"
  }
  erzeuge baseline "$SRC" yuv420p 8 -profile:v baseline -g 4 -bf 0
  erzeuge main "$SRC" yuv420p 24 -profile:v main -bf 3 -refs 4 -x264-params weightp=2:b-pyramid=normal:weightb=1
  erzeuge ueberblendung "$SRC,fade=in:0:20" yuv420p 24 -profile:v main -x264-params weightp=2:bframes=3:b-adapt=0
  erzeuge high "$SRC" yuv420p 8 -profile:v high -x264-params cqm=jvt:8x8dct=1:slices=3
  erzeuge high10 "$SRC" yuv420p10le 8 -profile:v high10
  erzeuge high422 "$SRC" yuv422p 8 -profile:v high422
  erzeuge high444 "$SRC" yuv444p 8 -profile:v high444
  erzeuge interlaced "$SRC" yuv420p 12 -x264-params tff=1:interlaced=1:pic-struct=1:nal-hrd=vbr:vbv-maxrate=500:vbv-bufsize=500
  # ffmpeg liest die Bildmasse aus syntax.264 allein nicht: ein gewoehnlicher Strom voran
  cat "$DATA/base.264" "$DATA/syntax.264" > "$TMP/comb.264"
  vergleich syntax "$TMP/comb.264"
else
  echo "SKIP ffmpeg mit libx264 fehlt -- Vergleich gegen trace_headers NICHT gemessen"
fi

for f in syntax base; do
  if H264_FRIST=600 lauf "$TMP/h264_dump" m "$DATA/$f.264" > "$TMP/mut.log" && grep -q '^DONE ' "$TMP/mut.log"; then
    ok "Mutation $f: $(cat "$TMP/mut.log")"
  else
    nok "Mutation $f"; tail -3 "$TMP/mut.log"
  fi
done

[ "$FEHL" = 0 ]
