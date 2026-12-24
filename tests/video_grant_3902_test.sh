#!/usr/bin/env bash
# tests/video_grant_3902_test.sh — #3902: die Pufferparser std.video.avi/mp4 kommen
# mit `grant []` aus; die Dateihilfen verlangen nur fs.read und fs.meta und laufen
# unter diesem Filter; AviExtractMjpegFrame bleibt erreichbar.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"
FEHLER=0
bau() { # name
  "$LYXC" "$TMP/$1.lyx" --std-path="$ROOT" -o "$TMP/$1" > "$TMP/$1.log" 2>&1 || { grep -i error "$TMP/$1.log" | head -3; echo "FAIL: $1 uebersetzt nicht"; FEHLER=1; return 1; }
}
lauf() { # name soll [argument]
  local ist; ist="$(ulimit -v 3000000; timeout 30 "$TMP/$1" ${3:+"$3"} 2>&1)"; local rc=$?
  [ "$rc" = 0 ] && [ "$ist" = "$2" ] && echo "PASS $1" || { echo "FAIL $1: rc=$rc '$ist' statt '$2'"; FEHLER=1; }
}
cat > "$TMP/puffer.lyx" <<'LYXEOF'
@capabilities([])
import std.video.avi grant [];
import std.video.mp4 grant [];
import std.alloc;

fn main(argc: int64, argv: pchar): int64 {
  var buf: int64 := alloc(16);
  var vid: int64 := alloc(64);
  PrintInt(AviMeta(buf, 16, vid)); PrintInt(Mp4Meta(buf, 16, vid)); PrintStr("\n"c);
  return 0;
}
LYXEOF
bau puffer && lauf puffer "00"

# Kleinstes gueltiges AVI: RIFF/AVI, LIST hdrl, avih mit 320x240.
python3 -I - "$TMP/k.avi" <<'PYEOF'
import struct, sys
avih = struct.pack("<14I", 40000, 0, 0, 0, 25, 0, 1, 0, 320, 240, 0, 0, 0, 0)
hdrl = b"hdrl" + b"avih" + struct.pack("<I", len(avih)) + avih
body = b"AVI " + b"LIST" + struct.pack("<I", len(hdrl)) + hdrl
open(sys.argv[1], "wb").write(b"RIFF" + struct.pack("<I", len(body)) + body)
PYEOF
cat > "$TMP/datei.lyx" <<'LYXEOF'
@capabilities([fs.read, fs.meta])
import std.video.avi grant [];
import std.video.avi_file grant [fs.read, fs.meta];
import std.video.mp4_file grant [fs.read, fs.meta];
import std.video.core;
import std.alloc;

fn main(argc: int64, argv: pchar): int64 {
  var vid: int64 := alloc(64); var n: int64 := alloc(8);
  var pfad: pchar := GetArg(1) as pchar;
  PrintInt(AviMetaFile(pfad, n, vid)); PrintStr(" "c);
  PrintInt(peek64(vid + VID_OFF_WIDTH)); PrintStr(" "c); PrintInt(peek64(n)); PrintStr(" "c);
  PrintInt(Mp4MetaFile(pfad, 0, vid)); PrintInt(AviMetaFile("/gibt/es/nicht"c, 0, vid)); PrintStr("\n"c);
  return 0;
}
LYXEOF
bau datei && lauf datei "1 320 $(stat -c %s "$TMP/k.avi") 00" "$TMP/k.avi"
exit $FEHLER
