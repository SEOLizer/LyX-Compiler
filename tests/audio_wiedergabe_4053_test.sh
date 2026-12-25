#!/usr/bin/env bash
# #4053: AudioPlayWAV/AudioPlayMP3 ueber das ALSA-file-Plugin (kein Tongeraet).
# Gemessen wird die WIRKUNG: die am Geraet angekommenen Abtastwerte gegen ffmpeg.
# Vorher verwarf AudioPlayMP3 den Block, der mit MPG123_DONE kommt (kurze Datei:
# AUDIO_ERROR). Unter Seccomp: die Liste aus docs/capabilities.md genuegt,
# `audio.play` allein gibt nichts frei (SIGSYS).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
L="$(PATH="$PATH:/sbin:/usr/sbin" ldconfig -p)"
command -v ffmpeg >/dev/null 2>&1 && [[ $L == *libmpg123.so.0* && $L == *libasound.so.2* ]] \
  || { echo "SKIP ffmpeg/libmpg123/libasound fehlt"; exit 0; }
FAIL=0
CAPS="fs.read, fs.write, fs.meta, fs.create, io.wait, network.unix, process.sched, process.fork, system.tty, memory.lock"
# bau <caps> <funktion> <datei>
bau() {
  cat > "$TMP/p.lyx" <<L
@capabilities([system.exit, system.memory.heap, audio.play$1])
unit main;
import std.audio.playback;
fn main(): int64 {
  var h: int64 := AudioOpen("file:$TMP/out.raw,raw"c);
  if (h == 0) { return 2; }
  var r: int64 := $2(h, "$TMP/$3"c);
  AudioClose(h);
  return 0 - r;
}
L
  rm -f "$TMP/out.raw"
  "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" >"$TMP/p.log" 2>&1 || { tail -5 "$TMP/p.log"; echo "FAIL Uebersetzung"; exit 1; }
}
for d in 0.3 0.05; do
  ffmpeg -loglevel error -y -f lavfi -i sine=frequency=440:duration=$d -ar 44100 -ac 2 -c:a pcm_s16le "$TMP/t.wav"
  ffmpeg -loglevel error -y -i "$TMP/t.wav" "$TMP/t.mp3" || { echo "SKIP ffmpeg ohne MP3-Encoder"; exit 0; }
  for f in "AudioPlayWAV t.wav" "AudioPlayMP3 t.mp3"; do
    set -- $f
    soll=$(ffmpeg -loglevel error -i "$TMP/$2" -f s16le - | wc -c)
    bau ", $CAPS" "$1" "$2"
    ( ulimit -c 0; ulimit -v 4000000; timeout 30 "$TMP/p" ) >/dev/null 2>&1; rc=$?
    ist=$(stat -c %s "$TMP/out.raw" 2>/dev/null || echo 0)
    # Inhalt, nicht nur Laenge: WAV bytegleich; MP3-Dekoder runden verschieden,
    # je Abtastwert hoechstens 2 Stufen Abstand.
    ffmpeg -loglevel error -y -i "$TMP/$2" -f s16le "$TMP/soll.raw"
    gleich=$(python3 -I -c 'import sys,array
a,b=(array.array("h",open(f,"rb").read()) for f in sys.argv[1:3])
print("ja" if len(a)==len(b) and max(abs(x-y) for x,y in zip(a,b))<=int(sys.argv[3]) else "nein")' "$TMP/out.raw" "$TMP/soll.raw" "$([ "$1" = AudioPlayWAV ] && echo 0 || echo 2)" 2>/dev/null)
    [ "$rc" = 0 ] && [ "$ist" = "$soll" ] && [ "$gleich" = ja ] && echo "PASS $1 ${d}s: $ist Bytes, Inhalt wie ffmpeg" || { echo "FAIL $1 ${d}s: rc=$rc $ist statt $soll Bytes, Inhalt $gleich"; FAIL=1; }
  done
done
bau "" AudioPlayWAV t.wav
( ulimit -c 0; timeout 30 "$TMP/p" >/dev/null 2>&1 ) 2>/dev/null; rc=$?
[ "$rc" = 159 ] && echo "PASS audio.play allein: gesperrt" || { echo "FAIL audio.play allein: rc=$rc"; FAIL=1; }
[ "$FAIL" = 0 ]
