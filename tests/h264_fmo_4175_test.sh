#!/usr/bin/env bash
# tests/h264_fmo_4175_test.sh -- #4175: std.codec.h264_dec dekodiert Slice-Gruppen
# (FMO, alle sieben Kartentypen), beliebige Slice-Reihenfolge (ASO) und laesst
# redundante Slices aus.
#
# libx264 erzeugt nichts davon, FFmpeg dekodiert kein FMO. Die Stroeme kommen
# aus tests/lib/h264_gen.lyx.in: nur I_PCM, Inhalt allein aus Bild und Adresse,
# Karten von Hand nach H.264 8.2.2. Jede Variante muss dieselben Bilder liefern
# wie der Strom mit einer Slice je Bild (dessen Pruefsumme die von FFmpeg ist).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -f "$TMP"/*; rmdir "$TMP"' EXIT   # nur flache Dateien
FEHL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FEHL=1; }
lauf() { ( ulimit -v 2000000; ulimit -c 0; timeout "${H264_FRIST:-120}" "$@" ); }
# FFmpeg 2026: ffmpeg -i fp.264 -f rawvideo - | sha256sum
SOLL=7f0e75f37902dec5067e6376fc2a196d08c61961d59f776435ca12ec9d8c228e

for p in h264_dec h264_gen; do
  cp "$ROOT/tests/lib/$p.lyx.in" "$TMP/$p.lyx"
  ( cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/$p.lyx" -o "$TMP/$p" ) > "$TMP/bau.log" 2>&1 \
    || { echo "FAIL Uebersetzung $p"; tail -20 "$TMP/bau.log"; exit 1; }
done
DEC="$TMP/h264_dec"
for s in fp fa fr f0 f1 f2 f3 f4 f5 f6 g1 g3 g4 g5; do
  lauf "$TMP/h264_gen" $s "$TMP/$s.264" || nok "Erzeugung $s"
done

lauf "$DEC" y "$TMP/fp.264" > "$TMP/fp.yuv"
[ "$(sha256sum < "$TMP/fp.yuv" | cut -d' ' -f1)" = "$SOLL" ] \
  && ok "fp: drei Bilder wie FFmpeg" || nok "fp weicht ab"
for s in fa fr f0 f1 f2 f3 f4 f5 f6 g1 g3 g4 g5; do
  lauf "$DEC" y "$TMP/$s.264" > "$TMP/$s.yuv"; rc=$?
  if [ $rc = 0 ] && ! cmp -s "$TMP/$s.264" "$TMP/fp.264" && cmp -s "$TMP/$s.yuv" "$TMP/fp.yuv"; then
    ok "$s: gleiche Bilder"
  else
    nok "$s (rc=$rc)"
  fi
done

# n-te Slice von f6 doppelt bzw. weg: beschaedigt (Exit 1), kein falsches Bild
schnitt() { # ziel mal
  LC_ALL=C awk -v RS='\0\0\1' -v ORS='' -v mal="$2" '
    BEGIN { for (k = 1; k < 256; k++) zeichen = zeichen sprintf("%c", k) }
    NR > 1 { t = index(zeichen, substr($0, 1, 1)) % 32; n = 1; if (t == 1 || t == 5) if (++i == 7) n = mal
             while (n-- > 0) printf "%c%c%c%s", 0, 0, 1, $0 }' "$TMP/f6.264" > "$1"
}
schnitt "$TMP/doppelt.264" 2
schnitt "$TMP/fehlt.264" 0
for n in doppelt fehlt; do
  lauf "$DEC" y "$TMP/$n.264" > "$TMP/e.yuv"; rc=$?
  [ $rc = 1 ] && [ "$(stat -c %s "$TMP/e.yuv")" -lt "$(stat -c %s "$TMP/fp.yuv")" ] \
    && cmp -s -n "$(stat -c %s "$TMP/e.yuv")" "$TMP/e.yuv" "$TMP/fp.yuv" \
    && ok "Slice $n: beschaedigt gemeldet" || nok "Slice $n: rc=$rc"
done

for s in f2 f3 f6 fr; do
  if H264_FRIST=600 lauf "$DEC" m "$TMP/$s.264" > "$TMP/mut.log" && grep -q '^DONE ' "$TMP/mut.log"; then
    ok "Mutation $s: $(cat "$TMP/mut.log")"
  else
    nok "Mutation $s"; tail -3 "$TMP/mut.log"
  fi
done

[ "$FEHL" = 0 ]
