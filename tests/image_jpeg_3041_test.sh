#!/usr/bin/env bash
# #3040/#3041/#3042: std.image — leeres Zielstruct, Baseline-JPEG, WebP-Zusage.
#
#  #3040 Es gab keine Funktion fuer die leere Huelle, in die ein Dekoder
#        schreibt. GrfImageAlloc(0,0) weist die Nullmasse ab (zu Recht), und
#        der Aufrufer musste alloc(GRF_SIZE) nehmen und GRF_OFF_PIXELS selbst
#        nullen -- Interna, die die Unit sonst verbirgt. Jetzt: GrfImageLeer().
#  #3041 JpegDecode dekodierte KEIN EINZIGES Baseline-JPEG. Vier Ursachen,
#        jede fuer sich ausreichend:
#          a) die Huffman-Dekodierung verglich den Code ROH gegen die Anzahl
#             der Codes einer Laenge, statt den Abstand zum Startcode dieser
#             Laenge (T.81 F.2.2.3, MINCODE/VALPTR). Der Bestand kommentierte
#             seine eigene Zeile mit "Wait, this resets code...".
#          b) der Scanbeginn lag zwei Byte zu weit: Ls zaehlt sich selbst mit,
#             wurde aber noch einmal um die zwei Laengenbytes erhoeht.
#          c) ctx wurde VOR der Farbumrechnung freigegeben, die daraus die
#             Abtastfaktoren liest -- mit std/alloc.lyx kam h0 als 0 zurueck
#             und px * h1 / h0 loeste SIGFPE aus.
#          d) die Quantisierungstabelle wurde zickzack eingelesen, aber
#             natuerlich geordnet angewandt, und die IDCT war keine skalierte
#             IDCT, sondern falsch (Verhaeltnis zur exakten Transformation nur
#             fuer k=0 und k=4 konstant).
#  #3042 Der Unit-Kopf von std.image.webp sagte VP8L lossless zu, WebpDecode
#        gab aber immer 0 zurueck, und WebpDecodeFile rief nur WebpMeta und
#        meldete dafuer ERFOLG -- rc 1 bei Pixelzeiger 0.
#
# Gemessen wird der WERT, nicht das Vorhandensein: die dekodierten Bildpunkte
# werden Pixel fuer Pixel gegen dieselbe Datei gehalten, wie Pillow sie liest.
# Ein Test, der nur "rc == 1" prueft, waere von drei der vier JPEG-Ursachen
# nicht beruehrt worden -- mit falscher Quantisierungsordnung und falscher IDCT
# dekodiert der Dekoder "erfolgreich" ein falsches Bild.
#
# TOLERANZEN, und warum sie so liegen:
#   einfarbig      max 1  -- nur der Gleichanteil, das muss aufs Byte stimmen
#   Graustufe      max 2  -- Luma und IDCT, kein Chroma-Weg
#   4:4:4          max 5  -- zusaetzlich die YCbCr-Rundung
#   4:2:0          max 8  -- zusaetzlich das Aufloesungsverfahren fuer Chroma.
# Der letzte Punkt ist KEIN Fehler: libjpeg loest Chroma per Default mit
# "fancy upsampling" auf (lineare Interpolation, Gewichte 9:3:3:1, mit
# alternierender Rundung), dieser Dekoder wiederholt den Chromawert ueber den
# 2x2-Block (Box-Filter). Dieselbe Datei ergibt deshalb je nach Decoder andere
# Bytes -- auch Browser unterscheiden sich darin.
#
# VORAUSSETZUNG wird gemessen, nicht vorausgesetzt (#1933): ohne Python mit
# Pillow entfaellt der Pixelvergleich; die Struktur- und Fehlerfaelle laufen
# immer.
#
# Alle Laeufe stehen unter `ulimit -v`.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

echo "--- std.image: leeres Struct, Baseline-JPEG, WebP-Zusage (#3040/#3041/#3042) ---"

# ── Teil 1: GrfImageLeer (#3040) ─────────────────────────────────────────────
cat > "$TMP/leer.lyx" <<'EOF'
unit main;
import std.io;
import std.image.core;
fn main(): int64 {
  var img: int64 := GrfImageLeer();
  if (img == 0) { PrintStrLn("leer=0"c); return 1; }
  PrintStr("w="c);      PrintInt(peek64(img + GRF_OFF_WIDTH));
  PrintStr(" h="c);     PrintInt(peek64(img + GRF_OFF_HEIGHT));
  PrintStr(" kan="c);   PrintInt(peek64(img + GRF_OFF_CHANNELS));
  PrintStr(" px="c);    PrintInt(peek64(img + GRF_OFF_PIXELS));
  PrintStr(" pixlen="c);PrintInt(peek64(img + GRF_OFF_PIXLEN));
  PrintStr(" resx="c);  PrintInt(peek64(img + GRF_OFF_RES_X));
  PrintStr("\n"c);
  // Freigeben muss ohne Pixelpuffer gehen.
  GrfImageFree(img);
  PrintStrLn("freigegeben"c);
  // Die Vorbedingung von GrfImageAlloc bleibt: ein Bild der Breite 0 ist keins.
  PrintStr("alloc00="c); PrintInt(GrfImageAlloc(0, 0)); PrintStr("\n"c);
  var echt: int64 := GrfImageAlloc(4, 4);
  PrintStr("alloc44_pixlen="c); PrintInt(peek64(echt + GRF_OFF_PIXLEN)); PrintStr("\n"c);
  return 0;
}
EOF
if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/leer.lyx" -o "$TMP/leer" >"$TMP/leer.log" 2>&1); then
  (ulimit -v 4000000; "$TMP/leer") > "$TMP/leer.out" 2>&1
  grep -q "^w=0 h=0 kan=0 px=0 pixlen=0 resx=0$" "$TMP/leer.out" \
    && ok "GrfImageLeer liefert eine genullte Huelle ohne Pixelpuffer" \
    || nok "GrfImageLeer liefert eine genullte Huelle" "$(head -1 "$TMP/leer.out")"
  grep -q "^freigegeben$" "$TMP/leer.out" \
    && ok "GrfImageFree vertraegt die leere Huelle" \
    || nok "GrfImageFree vertraegt die leere Huelle" "kein Durchlauf"
  # Gegenseite: die Vorbedingung bleibt, GrfImageLeer hebelt sie nicht aus.
  grep -q "^alloc00=0$" "$TMP/leer.out" \
    && ok "GrfImageAlloc(0,0) weist Nullmasse weiterhin ab" \
    || nok "GrfImageAlloc(0,0) weist Nullmasse ab" "$(grep '^alloc00=' "$TMP/leer.out")"
  grep -q "^alloc44_pixlen=64$" "$TMP/leer.out" \
    && ok "GrfImageAlloc(4,4) legt weiterhin 64 Byte Pixel an" \
    || nok "GrfImageAlloc(4,4) legt 64 Byte an" "$(grep '^alloc44' "$TMP/leer.out")"
else
  nok "Struct-Programm uebersetzt" "$(tail -2 "$TMP/leer.log")"
fi

# ── Teil 2: WebP meldet keinen Erfolg ohne Pixel (#3042) ─────────────────────
if command -v ffmpeg >/dev/null 2>&1; then
  ffmpeg -v error -f lavfi -i "color=c=red:s=32x24:d=1" -frames:v 1 -lossless 1 \
      -y "$TMP/l.webp" 2>/dev/null
  cat > "$TMP/webp.lyx" <<'EOF'
unit main;
import std.io;
import std.image.core;
import std.image.webp;
fn main(): int64 {
  var img: int64 := GrfImageLeer();
  var rc: int64 := WebpDecodeFile("@@W@@"c as int64, 0, img);
  PrintStr("decode_rc="c); PrintInt(rc); PrintStr("\n"c);
  PrintStr("pixptr="c); PrintInt(peek64(img + GRF_OFF_PIXELS)); PrintStr("\n"c);
  var img2: int64 := GrfImageLeer();
  PrintStr("meta_rc="c); PrintInt(WebpMetaFile("@@W@@"c)); PrintStr("\n"c);
  return 0;
}
EOF
  # WebpMetaFile gibt es nicht -- die Masse kommen ueber den Puffer. Zeile raus.
  sed -i '/WebpMetaFile/d; /var img2/d' "$TMP/webp.lyx"
  sed -i "s|@@W@@|$TMP/l.webp|g" "$TMP/webp.lyx"
  if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/webp.lyx" -o "$TMP/webp" >"$TMP/webp.log" 2>&1); then
    (ulimit -v 4000000; "$TMP/webp") > "$TMP/webp.out" 2>&1
    # Beide Seiten einer Aussage: solange keine Pixel entstehen, MUSS der
    # Rueckgabewert 0 sein -- und wenn er 1 ist, MUESSEN Pixel da sein.
    rc="$(sed -n 's/^decode_rc=//p' "$TMP/webp.out")"
    pp="$(sed -n 's/^pixptr=//p' "$TMP/webp.out")"
    if [ "$rc" = "1" ] && [ "$pp" = "0" ]; then
      nok "WebpDecodeFile meldet keinen Erfolg ohne Pixel" "rc=1 bei pixptr=0"
    elif [ "$rc" = "0" ] && [ "$pp" = "0" ]; then
      ok "WebpDecodeFile meldet rc 0, solange keine Pixel entstehen (#3042 offen)"
    elif [ "$rc" = "1" ] && [ "$pp" != "0" ]; then
      ok "WebpDecodeFile liefert Pixel und meldet Erfolg"
    else
      nok "WebpDecodeFile: rc und Pixelzeiger passen zusammen" "rc=$rc pixptr=$pp"
    fi
  else
    nok "WebP-Programm uebersetzt" "$(tail -2 "$TMP/webp.log")"
  fi
else
  echo "SKIP ffmpeg fehlt -- WebP-Teil entfaellt"
fi

# ── Teil 3: Baseline-JPEG, Pixel gegen Pillow (#3041) ────────────────────────
if ! python3 -c "import PIL" >/dev/null 2>&1; then
  echo "SKIP Pillow fehlt -- der Pixelvergleich entfaellt"
else
  python3 - "$TMP" <<'PYEOF'
import sys
from PIL import Image
T = sys.argv[1]
Image.new('RGB', (64, 48), (255, 0, 0)).save(T + '/rot.jpg', quality=95)
Image.new('L',   (64, 48), 90).save(T + '/grau.jpg', quality=95)
g = Image.new('RGB', (64, 48))
g.putdata([((x * 4) % 256, (y * 5) % 256, 128) for y in range(48) for x in range(64)])
g.save(T + '/v420.jpg', quality=95)                 # Pillow-Vorgabe: 4:2:0
g.save(T + '/v444.jpg', quality=95, subsampling=0)  # kein Subsampling
g.convert('L').save(T + '/vgrau.jpg', quality=95)   # eine Komponente
PYEOF

  # Lyx-Programm: dekodieren und als PPM ablegen, damit Pillow es lesen kann.
  cat > "$TMP/ppm.lyx.vorlage" <<'EOF'
unit main;
import std.io;
import std.alloc;
import std.fs;
import std.image.core;
import std.image.jpeg;
fn main(): int64 {
  var img: int64 := GrfImageLeer();
  if (JpegDecodeFile("@@IN@@"c as int64, 0, img) != 1) { PrintStrLn("DECODE-FEHLER"c); return 1; }
  var w: int64 := peek64(img + GRF_OFF_WIDTH);
  var h: int64 := peek64(img + GRF_OFF_HEIGHT);
  var px: int64 := peek64(img + GRF_OFF_PIXELS);
  if (px == 0) { PrintStrLn("KEINE PIXEL"c); return 1; }
  var out: int64 := alloc(w * h * 3 + 64);
  var n: int64 := 0;
  poke8(out + n, 80); n += 1; poke8(out + n, 54); n += 1; poke8(out + n, 10); n += 1;
  var z: pchar := IntToStr(w); var zi: int64 := 0;
  while (peek8(z as int64 + zi) != 0) { poke8(out + n, peek8(z as int64 + zi)); n += 1; zi += 1; }
  poke8(out + n, 32); n += 1;
  z := IntToStr(h); zi := 0;
  while (peek8(z as int64 + zi) != 0) { poke8(out + n, peek8(z as int64 + zi)); n += 1; zi += 1; }
  poke8(out + n, 10); n += 1;
  poke8(out + n, 50); n += 1; poke8(out + n, 53); n += 1; poke8(out + n, 53); n += 1;
  poke8(out + n, 10); n += 1;
  var i: int64 := 0;
  while (i < w * h) {
    poke8(out + n, peek8(px + i * 4));     n += 1;
    poke8(out + n, peek8(px + i * 4 + 1)); n += 1;
    poke8(out + n, peek8(px + i * 4 + 2)); n += 1;
    i += 1;
  }
  WriteFile("@@OUT@@"c, out as pchar, n);
  PrintStr("ok "c); PrintInt(w); PrintStr("x"c); PrintInt(h); PrintStr("\n"c);
  return 0;
}
EOF

  pruefe() {   # $1 Name  $2 erlaubte Hoechstabweichung  $3 Begruendung
    local name="$1" grenze="$2" grund="$3"
    sed "s|@@IN@@|$TMP/$name.jpg|; s|@@OUT@@|$TMP/$name.ppm|" \
        "$TMP/ppm.lyx.vorlage" > "$TMP/ppm_$name.lyx"
    if ! (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/ppm_$name.lyx" -o "$TMP/ppm_$name" \
            >"$TMP/ppm_$name.log" 2>&1); then
      nok "$name: Programm uebersetzt" "$(tail -2 "$TMP/ppm_$name.log")"; return
    fi
    (ulimit -v 4000000; timeout 120 "$TMP/ppm_$name") > "$TMP/ppm_$name.out" 2>&1
    if ! grep -q "^ok " "$TMP/ppm_$name.out"; then
      nok "$name: wird dekodiert" "$(head -1 "$TMP/ppm_$name.out")"; return
    fi
    local mess
    mess="$(python3 - "$TMP/$name.ppm" "$TMP/$name.jpg" <<'PYEOF'
import sys
from PIL import Image
a = Image.open(sys.argv[1]).convert('RGB')
b = Image.open(sys.argv[2]).convert('RGB')
if a.size != b.size:
    print("GROESSE %s != %s" % (a.size, b.size)); raise SystemExit
pa = list(a.convert("RGB").tobytes()); pb = list(b.convert("RGB").tobytes())
d = [abs(x - y) for x, y in zip(pa, pb)]
print("%d %.2f" % (max(d), sum(d) / len(d)))
PYEOF
)"
    local maxab mittel
    maxab="$(echo "$mess" | awk '{print $1}')"
    mittel="$(echo "$mess" | awk '{print $2}')"
    if [ -z "$maxab" ] || ! [ "$maxab" -eq "$maxab" ] 2>/dev/null; then
      nok "$name: Pixelvergleich" "$mess"; return
    fi
    if [ "$maxab" -le "$grenze" ]; then
      ok "$name: Pixel stimmen mit Pillow ueberein (max $maxab <= $grenze, mittel $mittel; $grund)"
    else
      nok "$name: Pixel stimmen mit Pillow ueberein" "max $maxab > $grenze, mittel $mittel"
    fi
  }

  pruefe rot   1 "nur der Gleichanteil"
  pruefe grau  1 "eine Komponente, nur Gleichanteil"
  pruefe vgrau 2 "Luma und IDCT, kein Chroma-Weg"
  pruefe v444  5 "zusaetzlich die YCbCr-Rundung"
  pruefe v420  8 "zusaetzlich Box- statt Fancy-Upsampling"

  # ── Gegenseiten: was NICHT dekodiert werden darf ───────────────────────────
  cat > "$TMP/ab.lyx.vorlage" <<'EOF'
unit main;
import std.io;
import std.image.core;
import std.image.jpeg;
fn main(): int64 {
  var img: int64 := GrfImageLeer();
  PrintStr("rc="c); PrintInt(JpegDecodeFile("@@IN@@"c as int64, 0, img)); PrintStr("\n"c);
  return 0;
}
EOF
  abweisen() {   # $1 Datei  $2 Beschreibung
    sed "s|@@IN@@|$1|" "$TMP/ab.lyx.vorlage" > "$TMP/ab.lyx"
    (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/ab.lyx" -o "$TMP/ab" >"$TMP/ab.log" 2>&1) \
      || { nok "$2: Programm uebersetzt" "$(tail -2 "$TMP/ab.log")"; return; }
    (ulimit -v 4000000; timeout 120 "$TMP/ab") > "$TMP/ab.out" 2>&1
    local rc=$?
    if [ "$rc" -ge 128 ]; then
      nok "$2 wird abgewiesen" "Absturz, rc=$rc"
    elif grep -q "^rc=0$" "$TMP/ab.out"; then
      ok "$2 wird abgewiesen"
    else
      nok "$2 wird abgewiesen" "$(head -1 "$TMP/ab.out")"
    fi
  }
  head -c 2048 /dev/urandom > "$TMP/muell.jpg"
  printf '\xff\xd8\xff\xd9' > "$TMP/leer.jpg"
  abweisen "$TMP/muell.jpg" "Zufallsbytes"
  abweisen "$TMP/leer.jpg"  "SOI direkt gefolgt von EOI (kein SOF, kein Scan)"
  abweisen "$TMP/gibtsnicht.jpg" "nicht vorhandene Datei"

  # Progressive bleibt ausdruecklich abgewiesen -- das sagt die Unit zu.
  if python3 -c "import PIL" >/dev/null 2>&1; then
    python3 - "$TMP" <<'PYEOF'
import sys
from PIL import Image
Image.new('RGB', (32, 24), (10, 200, 30)).save(sys.argv[1] + '/prog.jpg',
                                               quality=90, progressive=True)
PYEOF
    abweisen "$TMP/prog.jpg" "progressives JPEG (SOF2, nicht zugesagt)"
  fi
fi

echo "PASS: $PASS  FAIL: $FAIL"
[ "$FAIL" -eq 0 ]
