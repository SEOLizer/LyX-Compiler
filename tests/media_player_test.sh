#!/usr/bin/env bash
# examples/media_player: picture, sound and timing, headless (SDL dummy drivers).
#   LYX_MEDIA_LIB     directory holding liblyxmedia.so.1
#   LYX_MEDIA_CORPUS  directory made by the media corpus script
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
if [ ! -e "${LYX_MEDIA_LIB:-}/liblyxmedia.so.1" ] || [ ! -e "${LYX_MEDIA_CORPUS:-}/film.mp4" ] \
   || ! ldconfig -p | grep -c 'libSDL2-2\.0\.so\.0' >/dev/null; then
  echo "SKIP media player: LYX_MEDIA_LIB / LYX_MEDIA_CORPUS not set or no libSDL2 -- NOTHING was tested here"
  exit 0
fi
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
C="$LYX_MEDIA_CORPUS"
FAIL=0
fail() { echo "FAIL $*"; FAIL=$((FAIL+1)); }

"$LYXC" "$ROOT/examples/media_player.lyx" -o "$TMP/player" --std-path="$ROOT" > "$TMP/build.log" 2>&1 \
  || { echo "FAIL build"; tail -5 "$TMP/build.log"; exit 1; }
export LD_LIBRARY_PATH="$LYX_MEDIA_LIB" SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy
play() { out="$( ulimit -v 4000000; timeout 60 "$TMP/player" "$@" 2>&1 )"; rc=$?; }
num() { sed -n "s/.*$1=\([0-9]*\).*/\1/p" <<<"$out" | head -1; }

# name, decoded pictures, audio samples per channel
for c in "film.mp4 100 192512" "vfr.mp4 75 0"; do
  read -r name frames samples <<<"$c"
  play "$C/$name"
  [ $rc -eq 0 ] || fail "$name rc=$rc: $out"
  [ "$(num frames)" = "$frames" ] || fail "$name frames: $out"
  [ "$(( $(num shown) + $(num dropped) ))" = "$frames" ] || fail "$name shown+dropped: $out"
  [ "$(num samples)" = "$samples" ] || fail "$name samples: $out"
  # 4 s of material has to take 4 s, not less (no clock) and not twice as long
  wall="$(num wall_ms)"; [ "$wall" -ge 3700 ] && [ "$wall" -le 8000 ] || fail "$name wall_ms=$wall"
done

# the rendered picture: at x=10 y=200 the test pattern is red
play "$C/film.mp4" --shot="$TMP/shot.raw"
[ "$(stat -c %s "$TMP/shot.raw" 2>/dev/null)" = 307200 ] || fail "shot size: $out"
read -r r g b _ <<<"$(od -An -tu1 -j $(( (200 * 320 + 10) * 4 )) -N4 "$TMP/shot.raw" 2>/dev/null)"
[ "${r:-0}" -gt 200 ] && [ "${g:-255}" -lt 60 ] && [ "${b:-255}" -lt 60 ] || fail "shot colour r=$r g=$g b=$b"

# HD material is BT.709. SDL converts with BT.601 unless told otherwise, which
# turns pure green into roughly r=20 b=9.
if command -v ffmpeg >/dev/null; then
  ffmpeg -v error -f lavfi -i color=c=0x00ff00:size=1280x720:rate=25:duration=1 \
    -vf scale=out_color_matrix=bt709:out_range=tv,format=yuv420p -colorspace bt709 -c:v libx264 -qp 0 "$TMP/hd.mp4"
  play "$TMP/hd.mp4" --shot="$TMP/hd.raw"
  read -r r g b _ <<<"$(od -An -tu1 -j $(( (360 * 1280 + 640) * 4 )) -N4 "$TMP/hd.raw" 2>/dev/null)"
  [ "${r:-255}" -lt 8 ] && [ "${g:-0}" -gt 247 ] && [ "${b:-255}" -lt 8 ] || fail "BT.709 colour r=$r g=$g b=$b"
else
  echo "SKIP BT.709 colour check: no ffmpeg"
fi

for c in "$C/abgeschnitten.mp4 -100" "$TMP/missing -115"; do
  read -r file code <<<"$c"
  play "$file"
  [ $rc -eq 1 ] && grep -qx "error=$code" <<<"$out" || fail "$file rc=$rc: $out"
done

if [ $FAIL -eq 0 ]; then echo "PASS media player"; else echo "FAIL media player ($FAIL)"; exit 1; fi
