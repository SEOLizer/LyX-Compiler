#!/bin/bash
# #2717: FrameDrawTitle zentrierte mit einer festen 10 statt mit der
# Titellaenge. Bei jedem Rahmen schmaler als 20 Spalten wurde die Spalte <= 0,
# und MoveCursor emittierte das ungeprueft -- `ESC[1;-5H` ist keine gueltige
# CUP-Sequenz. WindowDraw ruft FrameDrawTitle, es war also EINE Stelle.
#
# #2722: Die Rahmenzeichen stimmten in keinem der drei Stile. Der duenne
# Rahmen zeichnete `[--]` / `\--^` (ASCII 91/93/92/94 bei Kommentaren, die
# ┌┐└┘ behaupteten), die beiden anderen gaben CP437-Codepunkte als Einzelbyte
# aus -- auf einem UTF-8-Terminal keine gueltige Folge.
#
# Geprueft wird am ERZEUGNIS: die Bytes der Ausgabe. Ein Test auf "es wurde
# gezeichnet" waere vorher gruen gewesen.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/sonde.lyx" <<'LYX'
import std.lyxvision.drivers;
import std.lyxvision.consts;
import std.lyxvision.frame;
import std.lyxvision.window;

fn main(): int64 {
  SetScreenSize(80, 24);
  PrintStr("[THIN]");
  var f: TFrame := FrameCreate(1, 1, 10, 4);
  FrameDrawTitle(f, "Titel", colorWhite);
  PrintStr("[DOUBLE]");
  var d: TFrame := FrameCreate(1, 1, 6, 3);
  d := FrameSetStyle(d, frDouble);
  FrameDraw(d);
  PrintStr("[BOX]");
  var b: TFrame := FrameCreate(1, 1, 6, 3);
  b := FrameSetStyle(b, frBox);
  FrameDraw(b);
  PrintStr("[LANG]");
  var k: TFrame := FrameCreate(1, 1, 5, 3);
  FrameDrawTitle(k, "VielZuLangerTitel", colorWhite);
  PrintStr("[KURZ12]");
  var k12: TFrame := FrameCreate(1, 1, 12, 3);
  FrameDrawTitle(k12, "VielZuLangerTitel", colorWhite);
  PrintStr("[KURZ9]");
  var k9: TFrame := FrameCreate(1, 1, 9, 3);
  FrameDrawTitle(k9, "Größenänderung", colorWhite);
  PrintStr("[ENG6]");
  var e6: TFrame := FrameCreate(1, 1, 6, 3);
  FrameDrawTitle(e6, "LangerName", colorWhite);
  PrintStr("[WIN]");
  var w: TWindow := WindowNew(1, 1, 10, 4, "Win");
  WindowDraw(w);
  PrintStr("[ENDE]");
  return 0;
}
LYX
if ! "$LYXC" --std-path="$REPO" "$T/sonde.lyx" -o "$T/sonde" > "$T/build.log" 2>&1 || [ ! -x "$T/sonde" ]; then
  echo "FAIL Sonde uebersetzt nicht:"; grep -iE 'error' "$T/build.log" | head -3
  echo "--- 0 PASS, 1 FAIL"; exit 1
fi
( ulimit -v 2000000; timeout 10 "$T/sonde" ) > "$T/out.bin" 2>/dev/null

# 1) Keine negative Spalte in der GESAMTEN Ausgabe. Das ist die Wirkung aus
#    #2717 -- und zwar unabhaengig davon, wo sie entstehen wuerde.
# grep -c liefert bei null Treffern rc 1; ein `|| echo 0` haengt dann eine
# ZWEITE Null an und der Vergleich scheitert. Darum nur der Rueckgabewert.
negativ=nein
grep -aqE $'\033\\[[0-9]+;-' "$T/out.bin" && negativ=ja
if [ "$negativ" = nein ]; then pr ok "keine ANSI-Sequenz mit negativer Spalte"
else pr no "ANSI-Sequenz mit negativer Spalte -- #2717 nicht behoben"; fi

# 2) Die Ausgabe ist gueltiges UTF-8. Das ist die Wirkung aus #2722: rohe
#    CP437-Bytes sind es nicht.
if iconv -f UTF-8 -t UTF-8 "$T/out.bin" >/dev/null 2>&1; then
  pr ok "Ausgabe ist gueltiges UTF-8 (keine rohen CP437-Bytes)"
else
  pr no "Ausgabe ist kein gueltiges UTF-8 -- #2722 nicht behoben"
fi

# 3) Die Zeichen selbst. Der duenne Rahmen muss die leichten Linien tragen,
#    der doppelte die doppelten, und der ASCII-Stil genau + - |.
abschnitt() { # von-Marke bis-Marke
  sed -n "s/.*\[$1\]\(.*\)\[$2\].*/\1/p" "$T/out.bin"
}
thin=$(abschnitt THIN DOUBLE)
dbl=$(abschnitt DOUBLE BOX)
box=$(abschnitt BOX LANG)

for z in $'┌' $'┐' $'└' $'┘' $'─' $'│'; do
  case "$thin" in *"$z"*) ;; *) pr no "duenner Rahmen: Zeichen '$z' fehlt"; thin_bad=1 ;; esac
done
[ -z "$thin_bad" ] && pr ok "duenner Rahmen tragt die leichten Linien (U+250x)"

for z in $'╔' $'╗' $'╚' $'╝' $'═' $'║'; do
  case "$dbl" in *"$z"*) ;; *) pr no "doppelter Rahmen: Zeichen '$z' fehlt"; dbl_bad=1 ;; esac
done
[ -z "$dbl_bad" ] && pr ok "doppelter Rahmen tragt die doppelten Linien (U+255x)"

# Gegenprobe: die alten Fehlzeichen duerfen NICHT mehr vorkommen. Ohne die
# Escape-Sequenzen vorher zu entfernen traf der Vergleich immer zu -- '[' steht
# in JEDER CUP-Sequenz.
thin_rein=$(printf '%s' "$thin" | sed 's/\x1b\[[0-9;]*[A-Za-z]//g')
case "$thin_rein" in
  *'['*|*']'*|*'\'*|*'^'*) pr no "duenner Rahmen enthaelt noch [ ] \\ ^ : '$thin_rein'" ;;
  *) pr ok "duenner Rahmen ohne die alten Zeichen [ ] \\ ^" ;;
esac

# Der ASCII-Stil: nur + - | als Rahmenzeichen, kein Byte ueber 0x7F.
if printf '%s' "$box" | LC_ALL=C grep -q '[^[:print:][:space:]]'; then
  : # Escape-Sequenzen enthalten ESC, das ist in Ordnung -- darum unten gezielt
fi
if printf '%s' "$box" | LC_ALL=C tr -d '\033[0-9;H' | LC_ALL=C grep -qE '^[-+|]*$'; then
  pr ok "ASCII-Stil zeichnet nur + - |"
else
  rest=$(printf '%s' "$box" | LC_ALL=C tr -d '\033[0-9;H')
  pr no "ASCII-Stil enthaelt fremde Zeichen: '$rest'"
fi

# 4) Der Titel steht zentriert. Gemessen am GERENDERTEN BILD, nicht an der
#    Bytefolge: seit #2746 geht jedes Zeichen einzeln in die Zellflaeche, eine
#    zusammenhaengende `ESC[1;2H Titel `-Sequenz gibt es nicht mehr. Was
#    zaehlt, ist was auf dem Schirm steht -- und das ist die bessere Messung.
cat > "$T/bild.lyx" <<'LYX'
import std.lyxvision.drivers;
import std.lyxvision.consts;
import std.lyxvision.frame;
import std.lyxvision.window;

fn main(): int64 {
  if (ScreenInit(40, 6) < 0) { PrintStr("KEINPUFFER\n"); return 1; }
  var f: TFrame := FrameCreate(1, 1, 10, 4);
  FrameDrawTitle(f, "Titel", colorWhite);
  ScreenFlush();
  PrintStr("\nZEILE2\n");
  ScreenClear();
  var w: TWindow := WindowNew(1, 1, 10, 4, "Win");
  WindowDraw(w);
  ScreenFlush();
  PrintStr("\nENDE\n");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/bild.lyx" -o "$T/bild" > "$T/bild.log" 2>&1 && [ -x "$T/bild" ]; then
  ( ulimit -v 2000000; timeout 10 "$T/bild" ) 2>/dev/null \
    | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' > "$T/bild.out"
  # Erste Zeile des ersten Bildes: Rahmen mit Titel. Spalte 2 bis 8 traegt
  # " Titel " (Breite 10, sichtbarer Block 7 Spalten, 1 + (10-7)/2 = 2).
  z1=$(head -1 "$T/bild.out")
  if [ "$(printf '%s' "$z1" | cut -c2-8)" = " Titel " ]; then
    pr ok "Titel steht im Bild auf Spalte 2..8 (Breite 10)"
  else
    pr no "Titel nicht auf Spalte 2..8: '$(printf '%s' "$z1" | cut -c1-12)'"
  fi
  # Fenstertitel: "Win" plus zwei Leerzeichen = 5 -> Spalte 3..7.
  zw=$(grep -n ZEILE2 "$T/bild.out" | head -1 | cut -d: -f1)
  zw=$((zw + 1))
  z2=$(sed -n "${zw}p" "$T/bild.out")
  if [ "$(printf '%s' "$z2" | cut -c3-7)" = " Win " ]; then
    pr ok "Fenstertitel steht im Bild auf Spalte 3..7"
  else
    pr no "Fenstertitel nicht auf Spalte 3..7: '$(printf '%s' "$z2" | cut -c1-12)'"
  fi
else
  pr no "Bild-Sonde uebersetzt nicht: $(grep -iE 'error' "$T/bild.log" | head -1)"
fi

# 5) Zu lange Titel werden mit "..." gekuerzt, nicht abgeschnitten und nicht
#    weggelassen. Gerechnet wird in SPALTEN, nicht in Bytes -- sonst endet der
#    Schnitt mitten in einer UTF-8-Folge.
abschnitt2() { sed -n "s/.*\[$1\]\(.*\)\[$2\].*/\1/p" "$T/out.bin"; }
rein() { printf '%s' "$1" | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' | sed 's/[─│┌┐└┘═║╔╗╚╝]//g'; }

lang=$(rein "$(abschnitt2 LANG KURZ12)")
k12=$(rein "$(abschnitt2 KURZ12 KURZ9)")
k9=$(rein "$(abschnitt2 KURZ9 ENG6)")
e6=$(rein "$(abschnitt2 ENG6 WIN)")

# Breite 12: platz = 10, davon 2 Leerzeichen und 3 Punkte -> 5 Zeichen Titel
if [ "$k12" = " VielZ... " ]; then
  pr ok "Breite 12: Titel gekuerzt auf ' VielZ... '"
else
  pr no "Breite 12: erwartet ' VielZ... ', gemessen '$k12'"
fi

# Breite 9: platz = 7, davon 2 Leerzeichen und 3 Punkte -> 2 Zeichen Titel.
# "Größenänderung" faengt mit G und r an -- kein Schnitt im Umlaut.
if [ "$k9" = " Gr... " ]; then
  pr ok "Breite 9: Titel mit Umlaut sauber auf ' Gr... ' gekuerzt"
else
  pr no "Breite 9: erwartet ' Gr... ', gemessen '$k9'"
fi

# Beide Seiten: bleibt kein Zeichen des Titels uebrig, wird NICHTS gezeichnet --
# "..." allein sagt nichts aus und ein Titel ueber den Ecken zerstoert den Rahmen.
if [ -z "$e6" ]; then
  pr ok "Breite 6: kein Platz fuer Titel plus ... -> Titel bleibt weg"
else
  pr no "Breite 6: erwartet keinen Titel, gemessen '$e6'"
fi
if [ -z "$lang" ]; then
  pr ok "Breite 5: Titel bleibt weg (Rahmen unversehrt)"
else
  pr no "Breite 5: erwartet keinen Titel, gemessen '$lang'"
fi

# Die Kuerzung darf die Ecken nicht ueberschreiben: der sichtbare Block ist
# hoechstens `platz` Spalten breit. Bei Breite 12 sind das 10.
n=$(printf '%s' "$k12" | wc -m)
if [ "$n" -le 10 ]; then
  pr ok "gekuerzter Block passt zwischen die Ecken ($n von 10 Spalten)"
else
  pr no "gekuerzter Block ist $n Spalten breit, erlaubt sind 10"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Rahmenzeichen stimmen in allen drei Stilen, Titel zentriert ohne negative Spalte (#2717, #2722)"
