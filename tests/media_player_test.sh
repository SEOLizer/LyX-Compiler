#!/usr/bin/env bash
# examples/media_player: picture, sound, timing and control bar, headless (SDL
# dummy drivers). tests/media/sdl_script.c clicks and presses keys.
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
  play "$C/$name" --exit=end
  [ $rc -eq 0 ] || fail "$name rc=$rc: $out"
  [ "$(num frames)" = "$frames" ] || fail "$name frames: $out"
  [ "$(( $(num shown) + $(num dropped) ))" = "$frames" ] || fail "$name shown+dropped: $out"
  [ "$(num samples)" = "$samples" ] || fail "$name samples: $out"
  # 4 s of material has to take 4 s, not less (no clock) and not twice as long
  wall="$(num wall_ms)"; [ "$wall" -ge 3700 ] && [ "$wall" -le 8000 ] || fail "$name wall_ms=$wall"
done

# the rendered picture: at x=10 y=200 the test pattern is red
play "$C/film.mp4" --exit=end --shot="$TMP/shot.raw"
[ "$(stat -c %s "$TMP/shot.raw" 2>/dev/null)" = 307200 ] || fail "shot size: $out"
read -r r g b _ <<<"$(od -An -tu1 -j $(( (200 * 320 + 10) * 4 )) -N4 "$TMP/shot.raw" 2>/dev/null)"
[ "${r:-0}" -gt 200 ] && [ "${g:-255}" -lt 60 ] && [ "${b:-255}" -lt 60 ] || fail "shot colour r=$r g=$g b=$b"

# HD material is BT.709. SDL converts with BT.601 unless told otherwise, which
# turns pure green into roughly r=20 b=9.
if command -v ffmpeg >/dev/null; then
  ffmpeg -v error -f lavfi -i color=c=0x00ff00:size=1280x720:rate=25:duration=1 \
    -vf scale=out_color_matrix=bt709:out_range=tv,format=yuv420p -colorspace bt709 -c:v libx264 -qp 0 "$TMP/hd.mp4"
  play "$TMP/hd.mp4" --exit=end --shot="$TMP/hd.raw"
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

# ---- control bar -------------------------------------------------------------
# film.mp4 is 320x240 and 4 s: the bar is 20 px high, play button x 0..20, stop
# 20..40, progress track 45..225, time display from x 235.
if command -v cc >/dev/null \
   && cc -shared -fPIC -O1 -o "$TMP/script.so" "$ROOT/tests/media/sdl_script.c" \
        "$(ldconfig -p | sed -n 's/.*libSDL2-2\.0\.so\.0 .*=> //p' | head -1)" -ldl 2>"$TMP/cc.log"; then
  # script FILE SCRIPT [ARGS]
  script() { local f="$1" sc="$2"; shift 2
    out="$( LD_PRELOAD="$TMP/script.so" SDL_SCRIPT="$sc" timeout 60 "$TMP/player" "$f" "$@" 2>&1 )"; rc=$?; }
  within() { local v; v="$(num "$1")"; [ $rc -eq 0 ] && [ -n "$v" ] && [ "$v" -ge "$2" ] && [ "$v" -le "$3" ] \
      || fail "$4: $1 not in $2..$3 (rc=$rc): $out"; }

  for c in "film.mp4 100" "vfr.mp4 75"; do
    read -r name frames <<<"$c"
    script "$C/$name" "1000 key 32;3000 key 32" --exit=end
    within wall_ms 5600 9000 "$name pause"
    within frames "$frames" "$frames" "$name pause"
  done

  script "$C/film.mp4" "6000 quit"                       # the end does not close
  within wall_ms 5900 9000 "stays open"; within pos_ms 3900 4000 "stays open"

  script "$C/film.mp4" "500 down 180 230;550 up 180 230" --exit=end      # 75 %
  within wall_ms 1200 3000 "forward"; within frames 30 50 "forward"; within pos_ms 3900 4000 "forward"

  script "$C/film.mp4" "2500 key 1073741904" --exit=end                  # left
  within wall_ms 6200 9000 "back"; within frames 150 175 "back"

  script "$C/film.mp4" "500 key 32;800 down 135 230;850 up 135 230;2000 quit"   # 50 %
  within pos_ms 1960 2040 "seek while paused"; within wall_ms 1900 3500 "seek while paused"

  script "$C/film.mp4" "500 key 32;800 down 90 230;900 move 180 230;1000 up 180 230;2000 quit"
  within pos_ms 2960 3040 "drag"

  script "$C/film.mp4" "1500 down 30 230;1550 up 30 230;2500 quit"       # stop
  within pos_ms 0 0 "stop"

  script "$C/film.mp4" "5000 down 90 230;5050 up 90 230;5300 key 32;9000 quit"  # after the end
  within frames 170 180 "seek after end"; within pos_ms 3900 4000 "seek after end"

  script "$C/film.mp4" "500 key 32;800 down 100 100;3000 quit" --exit=end # click on the picture plays again
  within frames 40 75 "click picture"

  script "$C/vfr.mp4" "500 key 32;800 down 135 230;850 up 135 230;1500 quit"
  within pos_ms 1700 2300 "vfr seek"

  # double click: full screen (the dummy display is larger than the video) and
  # back, playback goes on. Esc leaves full screen first and quits second.
  size() { stat -c %s "$TMP/fs.raw" 2>/dev/null; }
  dc="500 down 100 100;600 dbl 100 100"
  SDL_DUMP="$TMP/fs.raw" script "$C/film.mp4" "$dc" --exit=end
  [ "$(size)" -gt 307200 ] || fail "double click: not full screen, $(size) bytes"
  within frames 100 100 "double click"; within wall_ms 3700 8000 "double click plays on"
  SDL_DUMP="$TMP/fs.raw" script "$C/film.mp4" "$dc;1500 down 100 100;1600 dbl 100 100" --exit=end
  [ "$(size)" = 307200 ] || fail "second double click: still full screen, $(size) bytes"
  script "$C/film.mp4" "$dc;1500 key 27;2000 quit"
  within wall_ms 1900 3500 "Esc leaves full screen"
  script "$C/film.mp4" "1000 key 27;3000 quit"
  within wall_ms 900 2000 "Esc quits in a window"

  # the pointer hides with the bar in full screen only, and comes back on movement
  cursor() { tr '\n' ' ' 2>/dev/null < "$TMP/cursor"; }
  SDL_CURSOR="$TMP/cursor" script "$C/film.mp4" "$dc;3300 move 50 50;3600 quit"
  [ "$(cursor)" = "0 1 " ] || fail "cursor in full screen: '$(cursor)'"
  rm -f "$TMP/cursor"
  SDL_CURSOR="$TMP/cursor" script "$C/film.mp4" "500 move 50 50;3600 quit"
  [ -z "$(cursor)" ] || fail "cursor in a window: '$(cursor)'"

  # ---- menu: a fake kdialog stands in. It fails without the environment, takes
  # one line of $TMP/picks per file dialog and logs what it was asked.
  mkdir -p "$TMP/bin"
  cat > "$TMP/bin/kdialog" <<'FAKE'
#!/bin/sh
[ "$FAKE_ENV" = yes ] || exit 3
[ -z "$FAKE_MISSING" ] || exit 127
printf '%s\n' "$*" >> "$FAKE_DIR/dlg.log"
case "$1" in --getopenfilename)
  [ -z "$FAKE_SLEEP" ] || exec sleep "$FAKE_SLEEP"
  pick="$(head -1 "$FAKE_DIR/picks" 2>/dev/null)"; sed -i 1d "$FAKE_DIR/picks" 2>/dev/null
  [ -n "$pick" ] || exit 1
  printf '%s\n' "$pick" ;;
esac
FAKE
  cat > "$TMP/bin/zenity" <<'FAKE'
#!/bin/sh
printf 'zenity %s\n' "$*" >> "$FAKE_DIR/dlg.log"
FAKE
  chmod +x "$TMP/bin/kdialog" "$TMP/bin/zenity"
  export FAKE_ENV=yes FAKE_DIR="$TMP" PATH="$TMP/bin:$PATH"
  pick() { : > "$TMP/dlg.log"; printf '%s\n' "$@" > "$TMP/picks"; }
  asked() { grep -c -- "$1" "$TMP/dlg.log" >/dev/null || fail "$2: dialog log '$(cat "$TMP/dlg.log")'"; }
  field_is() { [ "$(num "$1")" = "$2" ] || fail "$3: $1 is not $2: $out"; }
  # menu: Datei 0..50, Hilfe 50..100 at y 0..20; rows of 20 px below
  open="300 down 10 10;400 down 10 30"

  pick "$C/vfr.mp4"
  script "$C/film.mp4" "$open" --exit=end
  asked getopenfilename "open"; within frames 80 100 "open vfr"; within pos_ms 3700 4000 "open vfr"; field_is handles 0 "open vfr"

  pick "$C/vfr.mp4" "$C/film.mp4"
  script "$C/film.mp4" "$open;1500 down 10 10;1600 down 10 30" --exit=end
  within frames 130 175 "open twice"; within samples 200000 260000 "sound is back"; field_is handles 0 "open twice"

  cp "$C/film.mp4" "$TMP/Mein Film (ü) [1].mp4"
  pick "$TMP/Mein Film (ü) [1].mp4"
  script "$C/vfr.mp4" "$open" --exit=end
  within samples 192000 193000 "odd path"; field_is handles 0 "odd path"

  pick ""
  script "$C/film.mp4" "$open" --exit=end
  field_is frames 100 "cancel while playing"; within wall_ms 3700 8000 "cancel while playing"
  pick ""
  script "$C/film.mp4" "1000 key 32;1100 down 10 10;1200 down 10 30;2500 quit"
  within pos_ms 800 1300 "cancel while paused"

  pick "$C/abgeschnitten.mp4"
  script "$C/film.mp4" "$open" --exit=end
  asked msgbox "broken file"; field_is frames 100 "broken file keeps the old one"; field_is handles 0 "broken file"

  : > "$TMP/dlg.log"
  FAKE_SLEEP=2 script "$C/film.mp4" "$open" --exit=end
  field_is frames 100 "slow dialog"; within wall_ms 5600 9000 "playback holds while the dialog is open"
  FAKE_SLEEP=20 script "$C/film.mp4" "$open;1500 quit"
  within wall_ms 1400 3000 "quit while the dialog is open"

  script "$C/film.mp4" "500 down 10 10;600 down 10 50"
  within wall_ms 500 1600 "menu Beenden"
  script "$C/film.mp4" "500 down 10 10;600 key 27;1500 quit"
  within wall_ms 1400 3000 "Esc closes the menu first"
  script "$C/film.mp4" "500 down 10 10;600 key 27;800 key 27;3000 quit"
  within wall_ms 700 1800 "second Esc quits"
  script "$C/film.mp4" "500 down 10 10;600 down 200 150;700 down 200 10" --exit=end
  within wall_ms 3700 5000 "clicks around the menu do not pause"

  : > "$TMP/dlg.log"
  script "$C/film.mp4" "500 down 60 10;600 down 60 30" --exit=end
  asked "msgbox media_player" "about"; field_is frames 100 "about"

  : > "$TMP/dlg.log"
  FAKE_MISSING=1 script "$C/film.mp4" "500 down 60 10;600 down 60 30" --exit=end
  asked "zenity --info" "zenity fallback"

  # progress bar: played part red, rest not
  SDL_DUMP="$TMP/bar.raw" script "$C/film.mp4" "800 key 32;900 down 135 230;950 up 135 230;1500 quit"
  px() { od -An -tu1 -j $(( (230 * 320 + $1) * 4 )) -N3 "$TMP/bar.raw" 2>/dev/null; }
  read -r r g b <<<"$(px 100)"; [ "${r:-0}" -gt 200 ] && [ "${g:-255}" -lt 60 ] || fail "bar played r=$r g=$g b=$b"
  read -r r g b <<<"$(px 200)"; [ "${g:-0}" -gt 60 ] || [ "${r:-255}" -lt 180 ] || fail "bar rest r=$r g=$g b=$b"

  # time display, paused at 2 s of 4: read the last digit of both times back as
  # 3x5 bits (digit 8 starts at x 263, digit 19 at x 307, both at y 227)
  digit() { local bits=0 y x v
    for y in 0 1 2 3 4; do for x in 0 1 2; do
      read -r v _ <<<"$(od -An -tu1 -j $(( ((227 + y) * 320 + $1 + x) * 4 )) -N3 "$TMP/bar.raw")"
      bits=$(( bits * 2 + (v > 230) ))
    done; done; echo "$bits"; }
  [ "$(digit 263)" = 29671 ] || fail "position digit is not 2: $(digit 263)"
  [ "$(digit 307)" = 23497 ] || fail "total digit is not 4: $(digit 307)"
else
  echo "SKIP control bar: no C compiler or SDL2 library -- the bar was NOT tested"
fi

if [ $FAIL -eq 0 ]; then echo "PASS media player"; else echo "FAIL media player ($FAIL)"; exit 1; fi
