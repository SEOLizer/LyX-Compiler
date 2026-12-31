#!/usr/bin/env bash
# tests/aac_ps_4178_test.sh -- #4178: std.codec.aac dekodiert HE-AACv2 (PS).
#
# 1. Eingecheckter Strom (Mono-LC-Kern von FFmpeg + SBR/PS-Nutzlast aus
#    tools/aac_sbr_strom.py ... ps: IID grob/fein, ICC, 10/20/34 Baender,
#    Mischung Ra/Rb, Aufloesungswechsel, 0 bis 4 Huellkurven): PCM gegen
#    FFmpeg, hoechstens 1 LSB, ADTS und roh.
# 2. AudioSpecificConfig: Objekttyp 29 und der Vermerk 0x548.
# 3. Mit ffmpeg: frisch erzeugter Strom.
# 4. Gekippte Bits und Kuerzungen der ersten 16 Rahmen.
# Nicht geprueft: IPD/OPD (nicht umgesetzt). Rahmen ohne ps_data halten die
# letzten Werte; FFmpeg rechnet dort anders (gemessen, hier nicht enthalten).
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
a, b = (array.array('h', open(p, 'rb').read()) for p in sys.argv[1:3])
if len(a) != len(b) or not a: sys.exit('Laenge %d/%d' % (len(a), len(b)))
m = max(abs(x - y) for x, y in zip(a, b))
print('%d Werte, groesster Abstand %d' % (len(a), m)); sys.exit(0 if m <= 1 else 1)
PY
cmp_() { python3 -I "$TMP/cmp.py" "$@" 2>&1; }

gzip -dc "$DATA/ps.pcm.gz" > "$TMP/ps.ref"
for art in d r; do
  ist="$(lauf "$D" $art "$DATA/ps.aac" "$TMP/ps.$art")"
  if [ "$ist" = "frames 66 44100 2" ] && m="$(cmp_ "$TMP/ps.ref" "$TMP/ps.$art")"; then
    ok "ps ($art): $m"
  else nok "ps ($art): $ist ${m:-}"; fi
  m=
done

asc() { # erwartet bytes...
  local soll="$1"; shift
  local ist; ist="$(lauf "$D" c "$@")"
  if [ "$ist" = "asc $soll" ]; then ok "AudioSpecificConfig $*: $soll"; else nok "AudioSpecificConfig $*: '$ist' statt '$soll'"; fi
}
asc "1 44100 2" 235 138 8 0                    # Objekttyp 29, Mono-Kern 22050
asc "1 44100 2" 19 136 86 229 165 72 128       # LC + 0x2b7 + 0x548, PS an
asc "1 44100 1" 19 136 86 229 160              # nur SBR: bleibt mono

if command -v ffmpeg >/dev/null 2>&1; then
  if ffmpeg -v error -y -f lavfi -i "anoisesrc=sample_rate=22050:color=brown:amplitude=0.3:seed=5" \
       -t 3 -ac 1 -c:a aac -b:a 32k -aac_pns 0 "$TMP/kern.aac" \
     && python3 -I "$ROOT/tools/aac_sbr_strom.py" "$ROOT/std/codec/aac_sbr_tables.lyx" "$TMP/kern.aac" "$TMP/neu.aac" 1 ps \
     && ffmpeg -v quiet -y -i "$TMP/neu.aac" -f s16le "$TMP/neu.ref" \
     && lauf "$D" d "$TMP/neu.aac" "$TMP/neu.pcm" > "$TMP/log" \
     && m="$(cmp_ "$TMP/neu.ref" "$TMP/neu.pcm")"; then
    ok "ffmpeg frisch: $m"
  else nok "ffmpeg frisch: ${m:-kein Lauf} $(cat "$TMP/log" 2>/dev/null)"; fi
else
  echo "SKIP ffmpeg fehlt -- frischer Strom NICHT gemessen"
fi

python3 -I - "$DATA/ps.aac" "$TMP/kurz.aac" <<'PY'
import sys
s, p = open(sys.argv[1], 'rb').read(), 0
for _ in range(16): p += ((s[p + 3] & 3) << 11) | (s[p + 4] << 3) | (s[p + 5] >> 5)
open(sys.argv[2], 'wb').write(s[:p])
PY
if AAC_FRIST=600 lauf "$D" m "$TMP/kurz.aac" > "$TMP/mut.log" && grep -q '^DONE ' "$TMP/mut.log"; then
  ok "ps verfaelscht/gekuerzt: $(grep '^DONE ' "$TMP/mut.log" | awk '{print $2" Faelle, "$3" abgewiesen"}'), kein Fehlzugriff"
else
  nok "ps verfaelscht/gekuerzt"; tail -3 "$TMP/mut.log"
fi

[ "$FEHL" = 0 ] && echo "ALL PASS" || echo "FEHLER"
exit "$FEHL"
