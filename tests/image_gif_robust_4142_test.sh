#!/usr/bin/env bash
# #4142: GifDecode stuerzte bei beschaedigter Eingabe ab bzw. lief endlos.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/bild_mutation.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
bild_bau gif GifDecode

# Repros aus dem Issue (woertlich)
echo 'R0lGODlhCQAHAPIAAH8Af/8AANQAKqoAVVUAqioA1AAA/wAAACH5BAAAAAAALAAAAAAJAAcAAFoTGLor/m/IOYG9l+i9i/+fIY5jAgA7' | base64 -d > "$TMP/crash.gif"
echo 'R0lGODlhCQAHAPIAAH8Af/8AANQAKqoAVVUAqioA1AAA/wAAACH5BAAAAAAALAAAAAAJAAcAAAMT3ror/m/IOYG9l+i9i/+fIY5jAgA7' | base64 -d > "$TMP/hang.gif"
# Gueltig: 9x7 und 37x23 interlaced (ImageMagick); Erwartung = Pixel vor dem Fix
base64 -d > "$TMP/g.gif" <<'B64'
R0lGODlhCQAHAPMAAP8AANQAK9UAK6oAVYAAf1UAqisA1CoA1QAA/4AAgAAAAAAAAAAAAAAAAAAA
AAAAACH5BAAAAAAALAAAAAAJAAcAAAQWEMg5hb136L2TJ15YjCRpnCiKrCwbAQA7
B64
base64 -d > "$TMP/gi.gif" <<'B64'
R0lGODlhJQAXAPQAAP8AAPMADOgAF9wAI9EALsUAOrkARq4AUaIAXZcAaIsAdIAAf38AgHQAi2gA
l10AolEArkYAuToAxS4A0SMA3BcA6AwA8wAA/4AAgAAAAAAAAAAAAAAAAAAAAAAAAAAAACH5BAAA
AAAALAAAAAAlABcAQAXMICCOZGmeKICsbOu+cIxEdG3feK5HRO//wKBwSGgYj8ikcslsVJ7QqHRK
rVYE2Kx2y+16BYaweEwum88GhXrNbrvfcMVjTq/b7/j8Y8Lv+/+AgYITF4WGh4iJiosXAY6PkJGS
k5QBA5eYmZqbnJ0DBaChoqOkpaYFB6mqq6ytrq8HCbKztLW2t7gJGLsMuwu8vQwMv7++GMTDGL3F
x7sOz9DR0tPU1Q4Q2Nna29zd3hAS4eLj5OXm5xIU6uvs7e7v8BQW8/T19vf4+RYhADs=
B64

bild_erwarte "Absturz-Eingabe liefert 0"  gif "$TMP/crash.gif" "0"
bild_erwarte "Haenger-Eingabe liefert 0"  gif "$TMP/hang.gif"  "0"
bild_erwarte "gueltig 9x7 pixelgleich"    gif "$TMP/g.gif"     "1 9 7 2788519834"
bild_erwarte "gueltig interlaced"         gif "$TMP/gi.gif"    "1 37 23 2193730040"
bild_mutiere "9x7"        gif "$TMP/g.gif"
bild_mutiere "interlaced" gif "$TMP/gi.gif"
exit $FEHL
