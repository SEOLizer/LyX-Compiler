#!/usr/bin/env bash
# tests/sentinel_wertebereich_3069_test.sh -- #3069, #3066, #3049, #3064, #3098, #2992:
# Fehlerwerte, die im gueltigen Wertebereich liegen, und ein Scan, der nie
# faendig wird.
#
# Gemeinsames Muster: die Funktion meldet einen Fehlschlag mit einem Wert, den
# sie auch als Ergebnis liefern koennte. Der Aufrufer kann beides nicht trennen,
# und der Fehler rechnet still weiter.
#
# #3069  LogF64(x <= 0) lieferte -1. ln(0,36787944) ist -1 -- der Fehlerwert war
#        ein gueltiger Logarithmus. Die Nachbarfunktion SqrtF64 machte es schon
#        richtig und gab NaN.
# #3066  std.prob lieferte in Fehlerfaellen 0.0. ProbNormalQuantile(0.5,0,1) ist
#        legitim 0.0, eine Korrelation von 0.0 heisst "kein linearer
#        Zusammenhang" -- beides nicht von einem abgewiesenen Parameter zu
#        unterscheiden.
# #3049  GeoAlongTrack lieferte nie ein Vorzeichen (acos gibt [0,pi]). Eine
#        Position VOR dem Start kam mit demselben Betrag heraus wie eine gleich
#        weit dahinter liegende.
# #3098  UsbFindDevice fand NIE ein Geraet: die Geraete-Ebene filterte auf
#        DT_REG, USB-Geraetedateien sind aber DT_CHR.
# #3064  USB_FIND_NOPERM war deklariert und wurde nirgends zurueckgegeben.
# #2992  IsoOpen meldete jeden Fehlergrund mit 0; ISO_ERR_NOTISO und
#        ISO_ERR_CORRUPT waren unerreichbar.
#
# Die Sollwerte sind unabhaengig gegengerechnet: std.prob gegen scipy/numpy,
# GeoAlongTrack gegen eine eigene Rechnung in Python, die ISO-Abbilder mit
# genisoimage erzeugt und gezielt verbogen.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

uebersetze() {
  if ! "$LYXC" --std-path=. "$1" -o "$2" > "$2.log" 2>&1; then
    nok "uebersetzt nicht: $(basename "$1") -- $(grep -m1 -iE 'error' "$2.log")"
    return 1
  fi
  return 0
}

# ───────────────────────────── #3069 + #3066: NaN statt Wert im Wertebereich
cat > "$TMP/z.lyx" <<'EOF'
unit main;
import std.io;
import std.string;
import std.math;
import std.prob;
import std.alloc;
fn f(n: pchar, v: f64): void { Print(n); Print(" "); PrintLn(FloatToStr(v, 6)); }
fn main(): int64 {
  f("log0"c,    LogF64(0.0));
  f("logneg"c,  LogF64(0.0 - 1.0));
  f("log_e"c,   LogF64(2.718281828459045));
  f("log_halb"c, LogF64(0.36787944117144233));
  f("sqrtneg"c, SqrtF64(0.0 - 1.0));

  f("q0"c,     ProbNormalQuantile(0.0, 0.0, 1.0));
  f("q1"c,     ProbNormalQuantile(1.0, 0.0, 1.0));
  f("qmed"c,   ProbNormalQuantile(0.5, 0.0, 1.0));
  f("qsig0"c,  ProbNormalQuantile(0.5, 0.0, 0.0));
  f("cdfsig0"c, ProbNormalCdf(1.0, 0.0, 0.0));
  f("tdf0"c,   ProbStudentTCdf(1.0, 0.0));

  var d: int64 := alloc(64);
  poke64(d, 0);
  f("mean0"c,  ProbMean(d, 0));
  f("var1"c,   ProbVarianceS(d, 1));
  f("serr1"c,  ProbStandardError(d, 1));

  // Legitime Nullen muessen Nullen bleiben: ausserhalb des Traegers ist die
  // Dichte wirklich null, das ist kein Fehlerfall.
  f("unif_unter"c, ProbUniformPdf(0.0, 1.0, 2.0));
  f("exp_neg"c,    ProbExponentialCdf(0.0 - 1.0, 1.0));
  f("binom_kgtn"c, ProbBinomialPmf(5, 3, 0.5));
  // und ein echtes Ergebnis derselben Funktionen:
  f("unif_drin"c,  ProbUniformPdf(1.5, 1.0, 2.0));
  f("binom_ok"c,   ProbBinomialPmf(1, 2, 0.5));
  return 0;
}
EOF

if uebersetze "$TMP/z.lyx" "$TMP/z"; then
  AUS="$("$TMP/z" 2>&1)"
  w() { printf '%s\n' "$AUS" | awk -v k="$1" '$1==k {print $2}'; }

  if [ "$(w log0)" = "-inf" ] && [ "$(w logneg)" = "nan" ]; then
    ok "#3069: LogF64 meldet ln(0) als -inf und ln(x<0) als NaN"
  else
    nok "#3069: log0=$(w log0) logneg=$(w logneg) -- erwartet -inf und nan"
  fi
  # Die Gegenprobe zum Fix: der Wert, der frueher als Fehlerwert diente, muss
  # als ERGEBNIS weiterhin herauskommen.
  if [ "$(w log_halb)" = "-1.000000" ] && [ "$(w log_e)" = "1.000000" ]; then
    ok "#3069: ln(0,36787944) ist weiterhin -1 und ln(e) ist 1 -- der frueher"
  else
    nok "#3069: log_halb=$(w log_halb) log_e=$(w log_e) -- erwartet -1.000000 und 1.000000"
  fi
  if [ "$(w sqrtneg)" = "nan" ]; then
    ok "#3069: SqrtF64 bleibt bei NaN -- beide Funktionen antworten jetzt gleich"
  else
    nok "#3069: sqrtneg=$(w sqrtneg) -- erwartet nan"
  fi

  if [ "$(w q0)" = "-inf" ] && [ "$(w q1)" = "inf" ]; then
    ok "#3066: ProbNormalQuantile liefert an den Raendern -inf und +inf (wie scipy)"
  else
    nok "#3066: q0=$(w q0) q1=$(w q1) -- erwartet -inf und inf"
  fi
  if [ "$(w qmed)" = "0.000000" ]; then
    ok "#3066: der Median bleibt 0.0 -- genau der Wert, der frueher auch Fehler hiess"
  else
    nok "#3066: qmed=$(w qmed) -- erwartet 0.000000"
  fi
  FEHL=""
  for K in qsig0 cdfsig0 tdf0 mean0 var1 serr1; do
    [ "$(w $K)" = "nan" ] || FEHL="$FEHL $K=$(w $K)"
  done
  if [ -z "$FEHL" ]; then
    ok "#3066: abgewiesene Parameter (sigma=0, df=0, n=0, n=1) liefern NaN"
  else
    nok "#3066: diese Faelle liefern kein NaN:$FEHL"
  fi
  # Zweite Seite: nicht pauschal alles auf NaN umstellen.
  FEHL=""
  for K in unif_unter exp_neg binom_kgtn; do
    [ "$(w $K)" = "0.000000" ] || FEHL="$FEHL $K=$(w $K)"
  done
  if [ -z "$FEHL" ] && [ "$(w unif_drin)" = "1.000000" ] && [ "$(w binom_ok)" = "0.500000" ]; then
    ok "#3066: ausserhalb des Traegers bleibt die Dichte 0.0, drinnen stimmt der Wert"
  else
    nok "#3066: Traegerfaelle:$FEHL unif_drin=$(w unif_drin) binom_ok=$(w binom_ok)"
  fi
fi

# ───────────────────────────── #3049: Vorzeichen der Laengsabweichung
cat > "$TMP/g.lyx" <<'EOF'
unit main;
import std.io;
import std.string;
import std.geo.sphere;
fn f(n: pchar, v: f64): void { Print(n); Print(" "); PrintLn(FloatToStr(v, 4)); }
fn main(): int64 {
  var von:  GeoPos := GeoPosNew(50.0, 10.0);
  var nach: GeoPos := GeoPosNew(52.0, 10.0);
  f("vor"c,    GeoAlongTrack(GeoPosNew(49.0, 10.0), von, nach) / 1852.0);
  f("mid"c,    GeoAlongTrack(GeoPosNew(51.0, 10.0), von, nach) / 1852.0);
  f("hinter"c, GeoAlongTrack(GeoPosNew(53.0, 10.0), von, nach) / 1852.0);
  f("start"c,  GeoAlongTrack(von, von, nach) / 1852.0);
  f("ziel"c,   GeoAlongTrack(nach, von, nach) / 1852.0);
  f("gesamt"c, GeoDistance(von, nach) / 1852.0);
  return 0;
}
EOF

if uebersetze "$TMP/g.lyx" "$TMP/g"; then
  AUS="$("$TMP/g" 2>&1)"
  g() { printf '%s\n' "$AUS" | awk -v k="$1" '$1==k {print $2}'; }
  if [ "$(g vor)" = "-60.0405" ]; then
    ok "#3049: 60 NM vor dem Start ergeben -60.0405 (unabhaengig in Python gerechnet)"
  else
    nok "#3049: vor=$(g vor) -- erwartet -60.0405"
  fi
  # Der Kern des Defekts: zwei verschiedene Positionen lieferten denselben Wert.
  if [ "$(g vor)" != "$(g mid)" ]; then
    ok "#3049: Position vor dem Start und dahinter sind unterscheidbar"
  else
    nok "#3049: vor und mid liefern beide $(g vor) -- nicht unterscheidbar"
  fi
  if [ "$(g mid)" = "60.0405" ] && [ "$(g hinter)" = "180.1216" ]; then
    ok "#3049: mittig +60.0405, hinter dem Ziel +180.1216 -- unveraendert richtig"
  else
    nok "#3049: mid=$(g mid) hinter=$(g hinter) -- erwartet 60.0405 und 180.1216"
  fi
  # Restdistanz: der Grund, warum das Vorzeichen zaehlt.
  REST="$(awk -v a="$(g gesamt)" -v b="$(g vor)" 'BEGIN{printf "%.4f", a-b}')"
  if [ "$REST" = "180.1216" ]; then
    ok "#3049: Strecke minus ATK ergibt vor dem Start 180.1216 NM statt 60.04"
  else
    nok "#3049: Strecke-ATK=$REST -- erwartet 180.1216"
  fi
  if [ "$(g ziel)" = "$(g gesamt)" ] && [ "$(g start)" = "0.0000" ]; then
    ok "#3049: am Ziel gleich der Streckenlaenge, am Startpunkt 0 (vorher NaN)"
  else
    nok "#3049: ziel=$(g ziel) gesamt=$(g gesamt) start=$(g start)"
  fi
fi

# ───────────────────────────── #3098 + #3064: USB-Scan
cat > "$TMP/u.lyx" <<'EOF'
unit main;
import std.io;
import std.alloc;
import std.hardware.usb_discovery;
fn z(n: pchar, v: int64): void { PrintStr(n); PrintStr(" "c); PrintInt(v); PrintStr("\n"c); }
fn main(): int64 {
  var d: int64 := alloc(128);
  // 0x1D6B/0x0002 ist der Linux-Root-Hub, auf jedem Linux mit USB vorhanden.
  z("hub"c,      UsbFindDevice(7531, 2, d));
  z("fantasie"c, UsbFindDevice(65535, 65534, d));
  // Die Entscheidungsregel einzeln, weil sich ein Geraet, das nur root lesen
  // darf, auf einer Maschine mit crw-rw-r-- nicht herstellen laesst.
  z("r_ok"c,       UsbFindErgebnis(1, 4, 0));
  z("r_noperm"c,   UsbFindErgebnis(0, 4, 4));
  z("r_notfound"c, UsbFindErgebnis(0, 4, 0));
  z("r_teil"c,     UsbFindErgebnis(0, 4, 3));
  z("r_leer"c,     UsbFindErgebnis(0, 0, 0));
  return 0;
}
EOF

if uebersetze "$TMP/u.lyx" "$TMP/u"; then
  AUS="$("$TMP/u" 2>&1)"
  u() { printf '%s\n' "$AUS" | awk -v k="$1" '$1==k {print $2}'; }

  # Vorbedingung unabhaengig feststellen, ohne lsusb und ohne root.
  HUB=0
  for V in /sys/bus/usb/devices/usb*/idVendor; do
    [ -r "$V" ] || continue
    if [ "$(cat "$V" 2>/dev/null)" = "1d6b" ]; then HUB=1; break; fi
  done

  if [ "$HUB" = "1" ]; then
    if [ "$(u hub)" = "0" ]; then
      ok "#3098: der Root-Hub wird gefunden (vorher fand UsbFindDevice NIE etwas)"
    else
      nok "#3098: hub=$(u hub) -- erwartet 0; /sys meldet einen Hub 1d6b"
    fi
    if [ "$(u fantasie)" = "-1" ]; then
      ok "#3098: ein nicht vorhandenes Geraet bleibt NOTFOUND -- beide Seiten gemessen"
    else
      nok "#3098: fantasie=$(u fantasie) -- erwartet -1"
    fi
  else
    echo "SKIP #3098: kein USB-Hub unter /sys/bus/usb/devices sichtbar (Container?)"
  fi

  if [ "$(u r_noperm)" = "-2" ] && [ "$(u r_notfound)" = "-1" ] &&
     [ "$(u r_teil)" = "-1" ] && [ "$(u r_leer)" = "-1" ] && [ "$(u r_ok)" = "0" ]; then
    ok "#3064: NOPERM nur wenn JEDE gesehene Geraetedatei an den Rechten scheiterte"
  else
    nok "#3064: ok=$(u r_ok) noperm=$(u r_noperm) notfound=$(u r_notfound) teil=$(u r_teil) leer=$(u r_leer) -- erwartet 0, -2, -1, -1, -1"
  fi
fi

# ───────────────────────────── #2992: ISO-Fehlergruende unterscheiden
ISODIR="$TMP/iso"
mkdir -p "$ISODIR/src"
echo hallo > "$ISODIR/src/a.txt"
if command -v genisoimage > /dev/null 2>&1 &&
   genisoimage -quiet -o "$ISODIR/gut.iso" "$ISODIR/src" 2>/dev/null; then
  head -c 20000 "$ISODIR/gut.iso" > "$ISODIR/kurz.iso"
  python3 - "$ISODIR" <<'PYEOF'
import struct, sys, shutil
d = sys.argv[1]
shutil.copy(f"{d}/gut.iso", f"{d}/nosig.iso")
b = bytearray(open(f"{d}/nosig.iso","rb").read()); b[16*2048+1] = ord('X')
open(f"{d}/nosig.iso","wb").write(b)
shutil.copy(f"{d}/gut.iso", f"{d}/verbogen.iso")
b = bytearray(open(f"{d}/verbogen.iso","rb").read())
off = 16*2048 + 156 + 2                      # Wurzel-Record, LBA little-endian
b[off:off+4] = struct.pack('<I', 999999)     # Wurzel liegt weit hinter dem Ende
open(f"{d}/verbogen.iso","wb").write(b)
PYEOF

  cat > "$TMP/i.lyx" <<EOF
unit main;
import std.io;
import std.alloc;
import std.iso;
fn t(n: pchar, p: pchar): void {
  var e: int64 := alloc(8);
  poke64(e, 99);
  var h: int64 := IsoOpenEx(p, e);
  PrintStr(n); PrintStr(" "c);
  if (h != 0) { PrintStr("handle"c); } else { PrintStr("null"c); }
  PrintStr(" "c); PrintInt(peek64(e)); PrintStr("\\n"c);
}
fn main(): int64 {
  t("gut"c,     "$ISODIR/gut.iso"c);
  t("fehlt"c,   "$ISODIR/gibtsnicht.iso"c);
  t("fremd"c,   "/etc/hostname"c);
  t("kurz"c,    "$ISODIR/kurz.iso"c);
  t("nosig"c,   "$ISODIR/nosig.iso"c);
  t("verbogen"c,"$ISODIR/verbogen.iso"c);
  PrintStr("altapi_gut "c);  PrintInt(IsoOpen("$ISODIR/gut.iso"c) != 0); PrintStr("\\n"c);
  PrintStr("altapi_fehlt "c); PrintInt(IsoOpen("$ISODIR/gibtsnicht.iso"c)); PrintStr("\\n"c);
  return 0;
}
EOF

  if uebersetze "$TMP/i.lyx" "$TMP/i"; then
    AUS="$("$TMP/i" 2>&1)"
    ih() { printf '%s\n' "$AUS" | awk -v k="$1" '$1==k {print $2}'; }
    ie() { printf '%s\n' "$AUS" | awk -v k="$1" '$1==k {print $3}'; }

    if [ "$(ih gut)" = "handle" ] && [ "$(ie gut)" = "0" ]; then
      ok "#2992: ein gueltiges Abbild oeffnet und meldet ISO_ERR_OK"
    else
      nok "#2992: gut=$(ih gut)/$(ie gut) -- erwartet handle/0"
    fi
    # Der Kern: vier verschiedene Ursachen, drei verschiedene Codes, und keiner
    # davon ist mehr die blanke 0 von frueher.
    if [ "$(ie fehlt)" = "2" ] && [ "$(ie fremd)" = "1" ] && [ "$(ie verbogen)" = "3" ]; then
      ok "#2992: Datei fehlt=IO(2), kein ISO=NOTISO(1), Wurzel ausserhalb=CORRUPT(3)"
    else
      nok "#2992: fehlt=$(ie fehlt) fremd=$(ie fremd) verbogen=$(ie verbogen) -- erwartet 2, 1, 3"
    fi
    if [ "$(ie nosig)" = "1" ] && [ "$(ie kurz)" = "1" ]; then
      ok "#2992: verbogene CD001-Signatur und abgeschnittenes Abbild melden NOTISO"
    else
      nok "#2992: nosig=$(ie nosig) kurz=$(ie kurz) -- erwartet je 1"
    fi
    if [ "$(printf '%s\n' "$AUS" | awk '$1=="altapi_gut" {print $2}')" = "1" ] &&
       [ "$(printf '%s\n' "$AUS" | awk '$1=="altapi_fehlt" {print $2}')" = "0" ]; then
      ok "#2992: IsoOpen verhaelt sich unveraendert -- Handle bzw. 0"
    else
      nok "#2992: IsoOpen hat sich geaendert: $(printf '%s\n' "$AUS" | grep altapi)"
    fi
  fi
else
  echo "SKIP #2992: genisoimage nicht vorhanden"
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
