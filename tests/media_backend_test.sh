#!/usr/bin/env bash
# std.media with liblyxmedia (C adapter over FFmpeg, not part of this repo):
# demux, decode, frame access, scaling, resource stability, damaged input.
#   LYX_MEDIA_LIB     directory holding liblyxmedia.so.1 (and nobackend/)
#   LYX_MEDIA_CORPUS  directory made by the media corpus script
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
if [ ! -e "${LYX_MEDIA_LIB:-}/liblyxmedia.so.1" ] || [ ! -e "${LYX_MEDIA_CORPUS:-}/film.mp4" ]; then
  echo "SKIP media backend: LYX_MEDIA_LIB / LYX_MEDIA_CORPUS not set -- NOTHING was tested here"
  exit 0
fi
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
C="$LYX_MEDIA_CORPUS"
FAIL=0
fail() { echo "FAIL $*"; FAIL=$((FAIL+1)); }

build() { "$LYXC" "$1" -o "$2" --std-path="$ROOT" "${@:3}" > "$TMP/build.log" 2>&1 || { fail "build $1"; tail -5 "$TMP/build.log"; exit 1; }; }
build "$ROOT/tests/media/backend.lyx" "$TMP/backend"
build "$ROOT/examples/media_probe.lyx" "$TMP/probe" --seccomp-trap
export LD_LIBRARY_PATH="$LYX_MEDIA_LIB"

printf '#EXTM3U\n#EXTINF:4,\nnot_to_be_opened.ts\n' > "$TMP/list.m3u8"
( ulimit -v 2000000; timeout 500 "$TMP/backend" "$C" "$TMP/list.m3u8" ); [ $? -eq 0 ] || fail "backend program"

# complete decode of the file based entry points, seccomp active. The sums are
# the first 8 bytes of sha256 over `ffmpeg -f rawvideo` / `-f s16le` output of
# the corpus files (FFmpeg 8.0.1).
while read -r name frames vsum samples asum; do
  out="$( ulimit -v 2000000; timeout 60 "$TMP/probe" "$C/$name" 2>&1 )" || fail "probe $name"
  got_v=$(printf '%s\n' "$out" | sed -n 's/^decoded .* frames=\([1-9][0-9]*\) samples=0 .* sha256=\(.*\)/\1 \2/p')
  got_a=$(printf '%s\n' "$out" | sed -n 's/^decoded .* frames=0 samples=\([1-9][0-9]*\) .* sha256=\(.*\)/\1 \2/p')
  [ "${got_v:-0 -}" = "$frames $vsum" ] || fail "$name video: $got_v"
  [ "${got_a:-0 -}" = "$samples $asum" ] || fail "$name audio: $got_a"
done <<'LIST'
mjpeg_pcm.avi 100 d8e52f864d120b78 192000 7172b9dacc0b6ac7
mpeg4_mp3.avi 100 ab16f4abe36a8551 193536 b9da1d37ab3ecc3f
film.mp4 100 78d7b873b0c8e32e 192512 d01512ea1532ca5e
umbenannt.dat 100 78d7b873b0c8e32e 192512 d01512ea1532ca5e
vp9.webm 100 a71fd1a902e6f5a6 192000 e4446323d2dbf475
vfr.mp4 75 8b5ad116cf304241 0 -
ton.ogg 0 - 192000 e4446323d2dbf475
LIST

# the other corpus entries: a truncated file is invalid data, manifests are not
# followed (streaming comes later)
while read -r name code; do
  out="$( ulimit -v 2000000; timeout 60 "$TMP/probe" "$C/$name" 2>&1 )"
  printf '%s\n' "$out" | grep -qx "error=$code" || fail "$name: $out"
done <<'LIST'
abgeschnitten.mp4 -100
hls_ts/index.m3u8 -112
hls_fmp4/index.m3u8 -112
dash/index.mpd -112
LIST

# variable frame rate: the intervals survive decoding
"$TMP/probe" "$C/vfr.mp4" | grep -q ' first_pts=0 last_pts=50176 gaps_ms=40,80 ' || fail "vfr time stamps"

# limits: more than 32 tracks, more than 8192x8192 pixels
if command -v ffmpeg >/dev/null; then
  maps=(); i=0; while [ $i -lt 33 ]; do maps+=(-map 0:a); i=$((i+1)); done
  ffmpeg -v error -f lavfi -i sine=duration=0.1 "${maps[@]}" -c:a pcm_s16le -f matroska "$TMP/tracks.mkv"
  ffmpeg -v error -f lavfi -i color=size=16384x4200:duration=0.04 -frames:v 1 -c:v mjpeg -f avi "$TMP/big.avi"
  for f in tracks.mkv big.avi; do
    out="$( ulimit -v 2000000; timeout 60 "$TMP/probe" "$TMP/$f" 2>&1 )"
    printf '%s\n' "$out" | grep -qx 'error=-103' || fail "limit $f: $out"
  done
else
  echo "SKIP limit files (no ffmpeg)"
fi

# an adapter with another ABI number is refused
if [ -e "$LYX_MEDIA_LIB/badabi/liblyxmedia.so.1" ]; then
  out="$(LD_LIBRARY_PATH="$LYX_MEDIA_LIB/badabi" "$TMP/probe" "$C/film.mp4")"
  printf '%s\n' "$out" | grep -qx 'error=-102' || fail "abi mismatch: $out"
else
  echo "SKIP abi mismatch (no badabi stub)"
fi

if command -v strace >/dev/null; then
  strace -f -e trace=openat,open,connect,socket -o "$TMP/strace" "$TMP/probe" "$TMP/list.m3u8" >/dev/null 2>&1
  grep -q 'list\.m3u8' "$TMP/strace" || fail "strace recorded nothing"
  grep -qE 'not_to_be_opened|connect\(|socket\(' "$TMP/strace" && fail "playlist was followed"
else
  echo "SKIP strace check"
fi

if [ -e "$LYX_MEDIA_LIB/nobackend/liblyxmedia.so.1" ]; then
  out="$(LD_LIBRARY_PATH="$LYX_MEDIA_LIB/nobackend" "$TMP/probe" "$C/film.mp4")"
  printf '%s\n' "$out" | grep -qx 'error=-112' || fail "nobackend: $out"
fi

# damaged input: the probe must end by itself with 0 or 1
N=0
hostile() {
  N=$((N+1))
  ( ulimit -v 2000000; timeout 20 "$TMP/probe" "$TMP/m" nohash >"$TMP/m.out" 2>&1 ); local rc=$?
  [ $rc -le 1 ] || fail "$1 rc=$rc"
  grep -q leaked_handles "$TMP/m.out" && fail "$1 leaked handles"
}
: > "$TMP/m"; hostile empty
head -c 100000 /dev/zero > "$TMP/m"; hostile zeros
for f in film.mp4 mjpeg_pcm.avi mpeg4_mp3.avi vp9.webm ton.ogg; do
  size=$(stat -c %s "$C/$f")
  for len in 1 12 64 1000 $((size / 3)) $((size / 2)) $((size - 7)); do
    head -c "$len" "$C/$f" > "$TMP/m"; hostile "$f cut $len"
  done
  # broken lengths near the start, then bit flips spread over the whole file
  for off in 4 24 32 40 48; do
    cp "$C/$f" "$TMP/m"; printf '\377\377\377\177' | dd of="$TMP/m" bs=1 seek=$off conv=notrunc status=none
    hostile "$f length@$off"
  done
  i=0
  while [ $i -lt 60 ]; do
    off=$(( (i * 7919 + 13) % size ))
    [ $((i % 2)) -eq 0 ] && off=$(( (i * 37 + 5) % 4096 % size ))
    cp "$C/$f" "$TMP/m"
    byte=$(od -An -tu1 -j $off -N1 "$TMP/m" | tr -d ' ')
    printf "\\$(printf '%03o' $(( byte ^ (1 << (i % 8)) )))" | dd of="$TMP/m" bs=1 seek=$off conv=notrunc status=none
    hostile "$f flip@$off"
    i=$((i+1))
  done
done
echo "damaged inputs run: $N"

[ $FAIL -eq 0 ] || { echo "FAIL media backend ($FAIL)"; exit 1; }
echo "PASS media backend"
