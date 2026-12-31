#!/usr/bin/env bash
# tests/mp4_samples_4179_test.sh -- #4179: Spuren und Proben aus std.video.mp4.
#
# 1. Eingecheckte Dateien aus tests/lib/mp4_fixtures.py (co64, stz2, ctts,
#    64-Bit-mdat) gegen die dort gerechnete Sollausgabe; Ablehnungen.
# 2. Mit ffmpeg: jede Probe (Lage, Groesse, DTS, PTS, Schluesselbild) und die
#    Laenge von avcC/AudioSpecificConfig gegen ffprobe.
# 3. Jedes Byte verfaelscht und jede Kuerzung, Eingabe vor einer Sperrseite.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
DATA="$ROOT/tests/data/mp4"
FEHL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FEHL=1; }
lauf() { ( ulimit -v 2000000; ulimit -c 0; timeout 120 "$@" ); }

cp "$ROOT/tests/lib/mp4_dump.lyx.in" "$TMP/mp4_dump.lyx"
( cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/mp4_dump.lyx" -o "$TMP/dump" ) > "$TMP/bau.log" 2>&1 \
  || { echo "FAIL Uebersetzung mp4_dump"; tail -20 "$TMP/bau.log"; exit 1; }

for f in plain co64 stz2_4 stz2_8 stz2_16; do
  if lauf "$TMP/dump" t "$DATA/$f.mp4" > "$TMP/$f.ist" && cmp -s "$TMP/$f.ist" "$DATA/$f.expected"; then
    ok "$f: $(wc -l < "$TMP/$f.ist") Zeilen wie erwartet"
  else
    nok "$f weicht ab"; diff "$DATA/$f.expected" "$TMP/$f.ist" | head -10
  fi
done

fall() { # name erwartete-zeile
  local ist; ist="$(lauf "$TMP/dump" t "$DATA/$1.mp4" | grep -m1 -E "^($2)\$")"
  [ -n "$ist" ] && ok "$1: $ist" || nok "$1: keine Zeile '$2'"
}
fall frag  'open 0 -2'
fall moof  'open 0 -2'
fall encv  'open 0 -2'
fall desc2 'end 0 -2 0 0'

gegen_ffprobe() { # name, ffmpeg-Ausgabeoptionen...
  local n="$1"; shift
  ffmpeg -v error -y -f lavfi -i testsrc=s=96x64:r=25 -f lavfi -i sine=r=44100 -t 2 -ac 2 \
    "$@" "$TMP/$n.mp4" 2> "$TMP/ff.log" || { nok "ffmpeg $n"; head -5 "$TMP/ff.log"; return; }
  ffprobe -v error -ignore_editlist 1 -show_entries packet=stream_index,pts,dts,size,pos,flags \
    -of compact=p=0 "$TMP/$n.mp4" | awk -F'|' '{
      for (i = 1; i <= NF; i++) { split($i, a, "="); v[a[1]] = a[2] }
      print v["stream_index"], v["pos"], v["size"], v["dts"], v["pts"], (v["flags"] ~ /K/ ? 1 : 0)
    }' | sort -s -n -k1,1 > "$TMP/$n.ff"
  lauf "$TMP/dump" t "$TMP/$n.mp4" > "$TMP/$n.all"
  grep -E '^[0-9]' "$TMP/$n.all" > "$TMP/$n.lyx"
  if [ -s "$TMP/$n.ff" ] && cmp -s "$TMP/$n.ff" "$TMP/$n.lyx"; then
    ok "ffprobe $n: $(wc -l < "$TMP/$n.ff") Proben gleich"
  else
    nok "ffprobe $n"; diff "$TMP/$n.ff" "$TMP/$n.lyx" | head -10
  fi
  # Laenge der Decoder-Konfiguration (Feld 12 der Spurzeile) je Spur
  local ff lyx
  ff="$(ffprobe -v error -show_entries stream=extradata_size -of csv=p=0 "$TMP/$n.mp4" | tr -d ',' | xargs)"
  lyx="$(awk '$1 == "track" { print $11 }' "$TMP/$n.all" | xargs)"
  [ -n "$ff" ] && [ "$ff" = "$lyx" ] && ok "ffprobe $n: Konfiguration $lyx Byte" || nok "ffprobe $n: Konfiguration '$lyx' statt '$ff'"
}

ENC="$(command -v ffprobe >/dev/null 2>&1 && ffmpeg -hide_banner -encoders 2>/dev/null)"
if grep -q libx264 <<< "$ENC" && grep -q ' aac ' <<< "$ENC"; then
  gegen_ffprobe bframes -c:v libx264 -pix_fmt yuv420p -bf 3 -g 10 -c:a aac
  gegen_ffprobe faststart -c:v libx264 -pix_fmt yuv420p -bf 0 -g 12 -c:a aac -movflags +faststart
  ffmpeg -v error -y -f lavfi -i testsrc=s=96x64:r=25 -t 1 -c:v libx264 -movflags frag_keyframe+empty_moov "$TMP/f.mp4"
  ist="$(lauf "$TMP/dump" t "$TMP/f.mp4" | head -1)"
  [ "$ist" = "open 0 -2" ] && ok "ffmpeg fragmentiert abgewiesen" || nok "ffmpeg fragmentiert: '$ist'"
else
  echo "SKIP ffmpeg/ffprobe mit libx264 und aac fehlt -- Vergleich NICHT gemessen"
fi

for f in plain co64 stz2_4 stz2_16; do
  if lauf "$TMP/dump" m "$DATA/$f.mp4" > "$TMP/mut.log" && grep -q '^DONE ' "$TMP/mut.log"; then
    ok "$f: $(cut -d' ' -f2 "$TMP/mut.log") verfaelschte/gekuerzte Eingaben ohne Absturz"
  else
    nok "$f: Absturz bei verfaelschter Eingabe"; tail -3 "$TMP/mut.log"
  fi
done
exit $FEHL
