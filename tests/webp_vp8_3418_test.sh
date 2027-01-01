#!/usr/bin/env bash
# tests/webp_vp8_3418_test.sh — #3418: VP8-Lossy-Dekoder (WebP) in std.image.webp.
#
# Gemessen wird der PIXELWERT, bitgenau gegen libwebp: Breite, Hoehe, Byte-
# laenge und FNV-1a-Pruefsumme ueber alle Pixel. Die Sollwerte stehen unten als
# Tabelle, aus libwebp 1.5.0 (WebPDecodeRGBA) erzeugt. Die Fixtures liegen
# eingecheckt unter tests/data/webp_vp8_3418/, damit der Test ohne Pillow
# und ohne Netz laeuft und nie stillschweigend uebersprungen wird.
#
# Gegenseite: Die Ablehnungsfaelle muessen rc 0 UND Pixelzeiger/-laenge 0
# liefern. Ein Dekoder, der fuer jede Datei irgendetwas ausgibt, faellt hier auf.
#
# Faelle:
#   Bildgroessen     1x1, 33x17 (ungerade), 61x130, 80x64, 200x150
#   Filter           normal, einfach (simple), Schaerfe 0/3/7, Filter aus, Filter max
#   Partitionen      2 und 8 Token-Partitionen (libwebp-Encoder mit low_memory=1)
#   Segmente         Segmentkarte mit 4 Segmenten; Quantisierung je Segment
#   Qualitaet        q1 (grob) bis q100 (fein), Methode 0
#   VP8X             abl_alpha/abl_anim waren bis #3489 Ablehnungsfaelle und
#                    liefern jetzt Pixel (mehr in webp_alph_anim_3489_test.sh)
#   Ablehnung        Zwischenbild, abgeschnittene Datei; Bool-Decoder liest hinter das Partitionsende
#                    (libwebp: NOT_ENOUGH_DATA; zwei Faelle aus dem Fuzzing)
#
#   Lf-Delta         ph_lfdelta (libvpx-Schluesselbild, ref/mode-Delta, #3489)
#   16-Bit-IDCT      ph_idct16_a..c: verzerrte Dateien mit extremen Koeffizienten;
#                    libwebp bricht in der vollen Transformation bei 16 Bit um (#3489)
#
# Nicht abgedeckt: Token-Wahrscheinlichkeits-Updates, Segment-absolut-Modus.
# Bekannte Abweichungen (4 x 6000 Mutanten gegen libwebp 1.5.0, #4189), nur
# ungueltige Stroeme:
#   andere Pixel bzw. anderes Urteil, wenn eine Partition mit 0xFF beginnt
#     (Bool-Dekoder startet mit Wert >= Bereich; kein Encoder erzeugt das).
#     libwebp verwirft dann beim Nachladen Bits, je nach Wortbreite seines Baus.
#   libwebp liest die letzte Partition bis zum Dateiende, auch ueber die
#     Chunk-Laenge hinaus (Fuellbyte); dieser Dekoder endet an der Chunk-Laenge.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"

D="$ROOT/tests/data/webp_vp8_3418"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# Sollwerte: Datei, dann "w h Bytes FNV1a" oder REJECT.
cat > "$TMP/erwartet.txt" <<'ERW'
gradient_1x1.webp 1 1 4 3700770392
text_33x17.webp 33 17 2244 871508601
noise_61x130.webp 61 130 31720 1662758358
ph37_ft1_sh7.webp 37 41 6068 2998385122
ph37_simple_sh7_seg0.webp 37 41 6068 1803246529
ph80_simple_sh3.webp 80 64 20480 4071964169
ph80_filter_off.webp 80 64 20480 2255428912
ph80_filter_max.webp 80 64 20480 3410966772
ph80_q1.webp 80 64 20480 298648827
ph80_q100.webp 80 64 20480 3868667444
ph80_m0.webp 80 64 20480 523370815
ph80_seg4.webp 80 64 20480 1907190457
ph200_parts2.webp 200 150 120000 573392193
ph200_parts8.webp 200 150 120000 573392193
ph_lfdelta.webp 10 68 2720 3328234444
ph_idct16_a.webp 80 64 20480 1165078374
ph_idct16_b.webp 80 64 20480 2100036173
ph_idct16_c.webp 80 64 20480 2671573910
abl_alpha.webp 24 20 1920 2966776222
abl_anim.webp 16 16 1024 204932549
abl_interframe.webp REJECT
abl_unsichtbar.webp REJECT
abl_abgeschnitten.webp REJECT
abl_eof_datenende_a.webp REJECT
abl_eof_datenende_b.webp REJECT
ERW

# Lyx-Seite: je Argument eine Zeile "rc w h pixlen fnv".
cat > "$TMP/probe.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.image.core;
import std.image.webp;
fn pruef(pfad: pchar) {
  var img: int64 := GrfImageLeer();
  var rc: int64 := WebpDecodeFile(pfad as int64, 0, img);
  PrintInt(rc); PrintStr(" ");
  PrintInt(peek64(img + GRF_OFF_WIDTH)); PrintStr(" ");
  PrintInt(peek64(img + GRF_OFF_HEIGHT)); PrintStr(" ");
  PrintInt(peek64(img + GRF_OFF_PIXLEN)); PrintStr(" ");
  var px: int64 := peek64(img + GRF_OFF_PIXELS);
  var hash: int64 := 2166136261;
  if (px != 0 && rc == 1) {
    var n: int64 := peek64(img + GRF_OFF_PIXLEN);
    var i: int64 := 0;
    while (i < n) {
      hash := (hash ^ peek8(px + i)) & 0xFFFFFFFF;
      hash := (hash * 16777619) & 0xFFFFFFFF;
      i += 1;
    }
  } else { hash := 0; }
  PrintInt(hash); PrintLn("");
}
fn main(argc: int64, argv: int64): int64 {
  var i: int64 := 1;
  while (i < argc) {
    pruef(peek64(argv + i * 8) as pchar);
    i += 1;
  }
  return 0;
}
LYXEOF

(cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/probe.lyx" -o "$TMP/probe") > "$TMP/c.log" 2>&1 \
  || { nok "Probe uebersetzt nicht" "$(grep -m1 -i 'error\|fehler' "$TMP/c.log")"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }

NAMEN=(); while read -r n _; do NAMEN+=("$n"); done < "$TMP/erwartet.txt"
ARGS=(); for n in "${NAMEN[@]}"; do ARGS+=("$D/$n"); done
mapfile -t GOT < <( (ulimit -v 4000000; timeout 300 "$TMP/probe" "${ARGS[@]}") 2>&1 )

if [ "${#GOT[@]}" -ne "${#NAMEN[@]}" ]; then
  nok "Anzahl Ausgaben" "erwartet ${#NAMEN[@]}, bekommen ${#GOT[@]}"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi

i=0
while read -r n rest; do
  got="${GOT[$i]}"; i=$((i+1))
  if [ "$rest" = "REJECT" ]; then
    # rc 0 und kein Pixelzeiger: Felder 1 (rc), 4 (Pixellaenge), 5 (Pruefsumme) je 0.
    if echo "$got" | awk 'NF==5 && $1==0 && $4==0 && $5==0 {f=1} END {exit !f}'; then
      ok "$n: abgelehnt (rc 0, keine Pixel)"
    else nok "$n" "erwartet Ablehnung, bekommen '$got'"; fi
  else
    erwartet="1 $rest"
    if [ "$got" = "$erwartet" ]; then
      ok "$n: $rest stimmt mit libwebp ueberein"
    else nok "$n" "erwartet '$erwartet', bekommen '$got'"; fi
  fi
done < "$TMP/erwartet.txt"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
