#!/usr/bin/env bash
# tests/aac_sbr_4177_test.sh -- #4177: std.codec.aac dekodiert HE-AAC (SBR).
#
# 1. Eingecheckte Stroeme (LC-Kern von FFmpeg + SBR-Nutzlast aus
#    tools/aac_sbr_strom.py: alle Gitterklassen, Kopplung, Sinus,
#    Kopfwechsel): PCM gegen FFmpeg, hoechstens 1 LSB. Die Mono-Referenz ist
#    der linke Kanal der FFmpeg-Ausgabe. sbr_wechsel (Saat 2) hat einen
#    Transienten am Rahmenende vor einem Kopfwechsel.
# 2. AudioSpecificConfig: SBR ausdruecklich angekuendigt; heruntergetaktetes
#    SBR wird abgewiesen.
# 3. Mit ffmpeg: frisch erzeugte Stroeme.
# 4. Gekippte Bits und Kuerzungen, Eingabe vor einer Sperrseite.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
DATA="$ROOT/tests/data/aac"
FEHL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FEHL=1; }
lauf() { ( ulimit -v 2000000; ulimit -c 0; timeout "${AAC_FRIST:-60}" "$@" ); }

cp "$ROOT/tests/lib/aac_dump.lyx.in" "$TMP/aac_dump.lyx"
( cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/aac_dump.lyx" -o "$TMP/aac_dump" ) > "$TMP/bau.log" 2>&1 \
  || { echo "FAIL Uebersetzung"; tail -20 "$TMP/bau.log"; exit 1; }
D="$TMP/aac_dump"

cat > "$TMP/cmp.py" <<'PY'
import array, sys
ref, ist, kan = sys.argv[1], sys.argv[2], int(sys.argv[3])
a, b = (array.array('h', open(p, 'rb').read()) for p in (ref, ist))
if len(a) == 2 * len(b) and kan == 1: a = a[0::2]
if len(a) != len(b) or not a: sys.exit('Laenge %d/%d' % (len(a), len(b)))
m = max(abs(x - y) for x, y in zip(a, b))
print('%d Werte, groesster Abstand %d' % (len(a), m)); sys.exit(0 if m <= 1 else 1)
PY
cmp_() { python3 -I "$TMP/cmp.py" "$@" 2>&1; }

for f in sbr_mono:1 sbr_stereo:2 sbr_wechsel:1; do
  k="${f#*:}"; f="${f%:*}"
  gzip -dc "$DATA/$f.pcm.gz" > "$TMP/$f.ref"
  for art in d r; do
    ist="$(lauf "$D" $art "$DATA/$f.aac" "$TMP/$f.$art")"
    if [ "$ist" = "frames 40 44100 $k" ] && m="$(cmp_ "$TMP/$f.ref" "$TMP/$f.$art" $k)"; then
      ok "$f ($art): $m"
    else nok "$f ($art): $ist ${m:-}"; fi
    m=
  done
done

asc() { # erwartet bytes...
  local soll="$1"; shift
  local ist; ist="$(lauf "$D" c "$@")"
  if [ "$ist" = "asc $soll" ]; then ok "AudioSpecificConfig $*: $soll"; else nok "AudioSpecificConfig $*: '$ist' statt '$soll'"; fi
}
asc "1 44100 2" 43 146 8 0               # Objekttyp 5, Kern 22050
asc "1 44100 2" 19 144 86 229 160        # LC mit nachgestelltem SBR-Vermerk
asc "-2 0 0" 18 8 86 229 165 72 0        # heruntergetaktet: Ausgabe = Kernrate

if command -v ffmpeg >/dev/null 2>&1; then
  for k in 1 2; do
    if ffmpeg -v error -y -f lavfi -i "anoisesrc=sample_rate=22050:color=brown:amplitude=0.3:seed=5" \
         -t 1.8 -ac $k -c:a aac -b:a $((k * 32))k -aac_pns 0 "$TMP/kern$k.aac" \
       && python3 -I "$ROOT/tools/aac_sbr_strom.py" "$ROOT/std/codec/aac_sbr_tables.lyx" "$TMP/kern$k.aac" "$TMP/neu$k.aac" $k \
       && ffmpeg -v quiet -y -i "$TMP/neu$k.aac" -f s16le "$TMP/neu$k.ref" \
       && lauf "$D" d "$TMP/neu$k.aac" "$TMP/neu$k.pcm" > "$TMP/log" \
       && m="$(cmp_ "$TMP/neu$k.ref" "$TMP/neu$k.pcm" $k)"; then
      ok "ffmpeg frisch, $k Kanaele: $m"
    else nok "ffmpeg frisch, $k Kanaele: ${m:-kein Lauf} $(cat "$TMP/log" 2>/dev/null)"; fi
    m=
  done
else
  echo "SKIP ffmpeg fehlt -- frische Stroeme NICHT gemessen"
fi

if AAC_FRIST=600 lauf "$D" m "$DATA/sbr_mono.aac" > "$TMP/mut.log" && grep -q '^DONE ' "$TMP/mut.log"; then
  ok "sbr_mono verfaelscht/gekuerzt: $(grep '^DONE ' "$TMP/mut.log" | awk '{print $2" Faelle, "$3" abgewiesen"}'), kein Fehlzugriff"
else
  nok "sbr_mono verfaelscht/gekuerzt"; tail -3 "$TMP/mut.log"
fi

[ "$FEHL" = 0 ] && echo "ALL PASS" || echo "FEHLER"
exit "$FEHL"
