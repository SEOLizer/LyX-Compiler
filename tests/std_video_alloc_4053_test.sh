#!/usr/bin/env bash
# tests/std_video_alloc_4053_test.sh — #4053: std.video.core/avi/mp4/avi_file/mp4_file
# zogen std.alloc; neben src.std.alloc waren alloc/free dann mehrdeutig.
# std.video.avi_mjpeg fehlt: std.image.core zieht std.alloc und std.fs selbst.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"
# 320x240-AVI, auf 16 MB aufgefuellt: bliebe der Lesepuffer stehen, reisst der
# Deckel unten lange vor dem 100. Aufruf.
python3 -I - "$TMP/k.avi" <<'PY'
import struct, sys
avih = struct.pack("<14I", 40000, 0, 0, 0, 25, 0, 1, 0, 320, 240, 0, 0, 0, 0)
hdrl = b"hdrl" + b"avih" + struct.pack("<I", len(avih)) + avih
body = b"AVI " + b"LIST" + struct.pack("<I", len(hdrl)) + hdrl
d = b"RIFF" + struct.pack("<I", len(body)) + body
open(sys.argv[1], "wb").write(d + bytes(16*1024*1024 - len(d)))
PY
cat > "$TMP/v.lyx" <<'L'
import src.std.alloc;
import std.video.core;
import std.video.avi;
import std.video.mp4;
import std.video.avi_file;
import std.video.mp4_file;

fn main(argc: int64, argv: pchar): int64 {
  var vid: int64 := alloc(VID_SIZE);
  var p: pchar := peek64((argv as int64) + 8) as pchar;
  var ok: int64 := 0;
  var g: int64 := alloc(8);
  var i: int64 := 0;
  while (i < 100) {
    ok := ok + AviMetaFile(p, 0, vid);
    poke64(g, 0);
    Mp4MetaFile(p, g, vid);
    i := i + 1;
  }
  AviMetaFile(p, 0, vid);
  PrintInt(ok); PrintStr(" "c); PrintInt(peek64(vid + VID_OFF_WIDTH)); PrintStr(" "c); PrintInt(peek64(g)); PrintStr("\n"c);
  return 0;
}
L
"$LYXC" "$TMP/v.lyx" --std-path="$ROOT" -o "$TMP/v" > "$TMP/v.log" 2>&1 || { grep -i error "$TMP/v.log" | head -4; echo "FAIL: uebersetzt nicht"; exit 1; }
ist="$(ulimit -v 1000000; timeout 60 "$TMP/v" "$TMP/k.avi" 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ "$ist" = "100 320 16777216" ] && { echo "PASS std_video_alloc_4053"; exit 0; }
echo "FAIL: rc=$rc '$ist' statt '100 320 16777216'"; exit 1
