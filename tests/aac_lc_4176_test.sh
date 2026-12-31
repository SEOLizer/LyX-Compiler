#!/usr/bin/env bash
# tests/aac_lc_4176_test.sh -- #4176: std.codec.aac dekodiert AAC-LC.
#
# 1. Eingecheckte Stroeme: PCM gegen die FFmpeg-Referenz in
#    tests/data/aac/*.pcm.gz, hoechstens 1 LSB Abstand (FFmpeg rechnet f32,
#    wir f64). syntax_*.aac baut tools/aac_syntax_strom.py: Zweige, die der
#    FFmpeg-Encoder nicht erzeugt. Derselbe Strom ueber ADTS und roh.
# 2. Was nicht dekodiert wird, wird abgewiesen (SBR, fremde Objekttypen, 5.1).
# 3. Mit ffmpeg: frische Stroeme je Werkzeug und Abtastrate; PNS ist Zufall
#    und wird an der Energie je Block gemessen.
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
import array, math, sys
a, b = (array.array('h', open(p, 'rb').read()) for p in sys.argv[2:4])
if len(a) != len(b) or not a: sys.exit('Laenge %d/%d' % (len(a), len(b)))
if sys.argv[1] == 'pcm':
    m = max(abs(x - y) for x, y in zip(a, b))
    print('%d Werte, groesster Abstand %d' % (len(a), m)); sys.exit(0 if m <= 1 else 1)
c, q = int(sys.argv[4]), []
for f in range(0, len(a), 1024 * c):
    for k in range(c):
        ex = sum(v * v for v in a[f + k:f + 1024 * c:c]); ey = sum(v * v for v in b[f + k:f + 1024 * c:c])
        if ex > 1024 * 100 * 100: q.append(10 * math.log10(ey / ex))
mittel, weit = sum(q) / len(q), max(map(abs, q))
print('%d Bloecke, Energie im Mittel %+.2f dB, hoechstens %.2f dB' % (len(q), mittel, weit))
sys.exit(0 if len(q) > 10 and abs(mittel) < 0.5 and weit < 3 else 1)
PY
cmp_() { python3 -I "$TMP/cmp.py" "$@" 2>&1; }

for f in syntax_mono syntax_stereo ton; do
  gzip -dc "$DATA/$f.pcm.gz" > "$TMP/$f.ref"
  for art in d r; do
    if lauf "$D" $art "$DATA/$f.aac" "$TMP/$f.$art" > "$TMP/log" && m="$(cmp_ pcm "$TMP/$f.ref" "$TMP/$f.$art")"; then
      ok "$f ($art): $m"
    else nok "$f ($art): $(cat "$TMP/log") ${m:-}"; fi
  done
done

asc() { # erwartet bytes...
  local soll="$1"; shift
  local ist; ist="$(lauf "$D" c "$@")"
  if [ "$ist" = "asc $soll" ]; then ok "AudioSpecificConfig $*: $soll"; else nok "AudioSpecificConfig $*: '$ist' statt '$soll'"; fi
}
asc "1 44100 2" 18 16
asc "1 22050 2" 19 144
asc "-2 0 0" 43 146 8 0                # Objekttyp 5 (SBR)
asc "-2 0 0" 18 8 86 229 165 72 0      # LC mit nachgestelltem SBR-Vermerk
asc "-2 0 0" 18 48                     # 6 Kanaele
asc "-2 0 0" 18 20                     # 960er Rahmen
asc "-2 0 0" 2 16                      # Objekttyp 0
# Fuellelement mit SBR-Daten (implizites HE-AAC)
printf '\xff\xf1\x50\x80\x01\x7f\xfc\xc5\xa0\x00\x0e' > "$TMP/sbr.aac"
ist="$(lauf "$D" d "$TMP/sbr.aac" "$TMP/x")"
case "$ist" in "frames -2 "*) ok "SBR-Daten im Fuellelement abgewiesen" ;; *) nok "SBR: $ist" ;; esac

if command -v ffmpeg >/dev/null 2>&1; then
  neu() { # name quelle abtastrate kanaele optionen...
    local n="$1" q="$2" hz="$3" k="$4"; shift 4
    ffmpeg -v error -y -f lavfi -i "$q" -t 1 -ar "$hz" -ac "$k" -c:a aac "$@" "$TMP/$n.aac" \
      && ffmpeg -v error -y -i "$TMP/$n.aac" -f s16le "$TMP/$n.ref" \
      && lauf "$D" d "$TMP/$n.aac" "$TMP/$n.pcm" > "$TMP/log"
  }
  pruefe() { local n="$1"; if neu "$@" && m="$(cmp_ pcm "$TMP/$n.ref" "$TMP/$n.pcm")"; then ok "ffmpeg $n: $m"; else nok "ffmpeg $n: ${m:-kein Lauf}"; fi; m=; }
  N="anoisesrc=sample_rate=48000:color=pink:amplitude=0.4:seed=1"
  K="aevalsrc='(random(0)-0.5)*exp(-mod(t\,0.021)*400)':s=48000"
  X="-aac_pns 0 -aac_tns 0 -aac_is 0 -aac_ms 0"
  pruefe ohne_werkzeuge "$N" 48000 2 $X -b:a 128k
  pruefe ms "$N" 48000 2 -aac_pns 0 -aac_tns 0 -aac_is 0 -aac_ms 1 -b:a 128k
  pruefe intensity "$N" 48000 2 -aac_pns 0 -aac_tns 0 -aac_is 1 -aac_ms 0 -b:a 48k
  pruefe tns "$K" 48000 2 -aac_pns 0 -b:a 160k
  for hz in 96000 88200 64000 44100 32000 24000 22050 16000 12000 11025 8000; do
    pruefe "r$hz" "$N" "$hz" 1 $X
  done
  if neu pns "$N" 44100 2 -aac_pns 1 -aac_tns 0 -aac_is 0 -aac_ms 0 -b:a 48k \
     && m="$(cmp_ energie "$TMP/pns.ref" "$TMP/pns.pcm" 2)"; then ok "ffmpeg pns: $m"; else nok "ffmpeg pns: ${m:-kein Lauf}"; fi
  if ffmpeg -v error -y -f lavfi -i sine=sample_rate=48000 -t 0.2 -ac 6 -c:a aac "$TMP/s51.aac"; then
    ist="$(lauf "$D" d "$TMP/s51.aac" "$TMP/x")"
    case "$ist" in "frames -2 "*) ok "5.1 abgewiesen" ;; *) nok "5.1: $ist" ;; esac
  fi
else
  echo "SKIP ffmpeg fehlt -- frische Stroeme und PNS NICHT gemessen"
fi

for f in syntax_mono syntax_stereo ton; do
  if AAC_FRIST=300 lauf "$D" m "$DATA/$f.aac" > "$TMP/mut.log" && grep -q '^DONE ' "$TMP/mut.log"; then
    ok "$f verfaelscht/gekuerzt: $(grep '^DONE ' "$TMP/mut.log" | awk '{print $2" Faelle, "$3" abgewiesen"}'), kein Fehlzugriff"
  else
    nok "$f verfaelscht/gekuerzt"; tail -3 "$TMP/mut.log"
  fi
done

[ "$FEHL" = 0 ] && echo "ALL PASS" || echo "FEHLER"
exit "$FEHL"
