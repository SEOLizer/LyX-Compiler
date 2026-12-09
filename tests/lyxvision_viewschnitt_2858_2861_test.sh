#!/bin/bash
# #2858: ViewWriteStr rechnete den Ursprung des Views auf und schrieb dann ueber
# WriteStr. Das Begrenzungsrechteck aus #2746 ist das des BILDSCHIRMS, nicht
# das des Views -- v.sizeX/v.sizeY gingen in die Rechnung gar nicht ein. Ein zu
# langer Text lief ueber den eigenen Rahmen hinaus und beschrieb fremde Flaeche:
# gemessen in hello_lyxvision.lyx reichte der Text von Box 2 (Spalten 45..74)
# bis Spalte 79 und loeschte dabei die rechte Rahmenlinie.
#
# #2861: Zwei Zeichensaetze im selben Bild -- Fensterrahmen als Unicode-Linien,
# Menue-Dropdown und DrawBox als ASCII. Die Zeichen stehen jetzt an einer
# Stelle (RahmenZeichen in std.lyxvision.drivers), die Auswahl ist ein Schalter
# am Treiber.
#
# Gemessen wird der WERT der Zelle am Rand, nicht dass irgendwo etwas steht:
# ein Test, der nur "Text vorhanden" prueft, waere vor dem Fix gruen gewesen.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
chk() { if [ "$2" = "$3" ]; then pr ok "$1 = '$3'"; else pr no "$1: erwartet '$2', gemessen '$3'"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# Ein winziger Terminalnachbau: ScreenFlush setzt je Zeile einmal den Cursor
# (CUP) und schreibt dann die Zellen der Reihe nach. Mehr braucht es nicht --
# und so haengt der Test an keinem fremden Paket.
cat > "$T/render.py" <<'PY'
import sys, re
roh = open(sys.argv[1], "rb").read().decode("utf-8", "replace")
breite, hoehe = int(sys.argv[2]), int(sys.argv[3])
bild = [[" "] * breite for _ in range(hoehe)]
x = y = 1
i = 0
while i < len(roh):
    c = roh[i]
    if c == "\x1b":
        m = re.match(r"\x1b\[([0-9;?]*)([A-Za-z])", roh[i:])
        if m:
            if m.group(2) == "H":
                teile = (m.group(1) or "1;1").split(";")
                y = int(teile[0] or 1)
                x = int(teile[1] or 1) if len(teile) > 1 else 1
            i += m.end()
            continue
        i += 1
        continue
    if c == "\n" or c == "\r":
        i += 1
        continue
    if 1 <= x <= breite and 1 <= y <= hoehe:
        bild[y - 1][x - 1] = c
    x += 1
    i += 1
for z in bild:
    print("".join(z))
PY

# ── 1) #2858: Text laenger als der View ─────────────────────────────────────
cat > "$T/schnitt.lyx" <<'LYX'
import std.lyxvision.view;
import std.lyxvision.types;
import std.lyxvision.consts;
import std.lyxvision.drivers;

fn main(): int64 {
  ScreenInit(80, 6);
  ScreenClear();
  // Zwei Views nebeneinander: der linke ist 10 Spalten breit (1..10), der
  // rechte beginnt bei 12. Was ueber Spalte 10 hinausgeht, gehoert dem
  // rechten View -- und genau dort landete der Text vorher.
  var links: TView := ViewCreate(1, 1, 10, 3);
  var rechts: TView := ViewCreate(12, 1, 10, 3);
  ViewWriteStr(rechts, 0, 0, "RRRRRRRRRR");
  // 30 Zeichen in einen 10 Spalten breiten View
  ViewWriteStr(links, 0, 0, "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123");
  // Zweite Zeile: ab Spalte 8, also nur noch 2 Spalten Platz
  ViewWriteStr(links, 7, 1, "XYZ123");
  // Rahmenzeile (y=0) bleibt erlaubt: der Bestand schreibt absichtlich dorthin
  ViewWriteStrAttr(links, 2, 2, "0123456789AB", colorWhite, colorBlue);
  // Vollstaendig ausserhalb: nichts darf erscheinen
  ViewWriteStr(links, 10, 0, "WEG");
  ViewWriteStr(links, 0, 3, "WEG2");
  ViewWriteStr(links, -3, 0, "WEG3");
  ScreenFlush();
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/schnitt.lyx" -o "$T/schnitt" > "$T/s.log" 2>&1 && [ -x "$T/schnitt" ]; then
  ( ulimit -v 2000000; timeout 20 "$T/schnitt" < /dev/null ) > "$T/s.bin" 2>/dev/null
  python3 -I "$T/render.py" "$T/s.bin" 80 6 > "$T/s.txt"
  z1=$(sed -n 1p "$T/s.txt"); z2=$(sed -n 2p "$T/s.txt"); z3=$(sed -n 3p "$T/s.txt")
  chk "#2858 Zeile 1, Spalten 1..10 tragen die ersten zehn Zeichen" \
      "ABCDEFGHIJ" "$(printf '%s' "$z1" | cut -c1-10)"
  # DIE Messung: Spalte 11 ist die Luecke, Spalte 12 gehoert dem rechten View.
  chk "#2858 Spalte 11 bleibt leer"            " "  "$(printf '%s' "$z1" | cut -c11-11)"
  chk "#2858 Spalte 12 traegt den FREMDEN Text" "R" "$(printf '%s' "$z1" | cut -c12-12)"
  chk "#2858 der rechte View ist unversehrt"   "RRRRRRRRRR" "$(printf '%s' "$z1" | cut -c12-21)"
  # Das '|' am Ende haengt an der Messung, nicht am Wert: eine
  # Kommandoersetzung wirft Leerzeichen am Ende sonst weg, und genau die
  # letzte Spalte ist hier die Aussage.
  # Der View belegt die Spalten 1..10; x=7 heisst absolut Spalte 8, es bleiben
  # also genau drei Spalten. Spalte 11 liegt schon ausserhalb.
  chk "#2858 Zeile 2: Spalten 8..10 tragen 'XYZ', Spalte 11 bleibt leer" \
      "XYZ |" "$(printf '%s|' "$(printf '%s' "$z2" | cut -c8-11)")"
  chk "#2858 Zeile 3 ab Spalte 3 gekuerzt auf die Viewbreite" \
      "01234567" "$(printf '%s' "$z3" | cut -c3-10)"
  chk "#2858 Zeile 3 Spalte 11 bleibt leer"    " "  "$(printf '%s' "$z3" | cut -c11-11)"
  # Beide Seiten: ausserhalb des Views erscheint NICHTS -- auch nicht am Rand.
  if grep -q 'WEG' "$T/s.txt"; then pr no "Text ausserhalb des Views wurde gezeichnet"
  else pr ok "#2858 Text ganz ausserhalb des Views erscheint nirgends"; fi
else
  pr no "Sonde 'schnitt' uebersetzt nicht: $(grep -iE 'error' "$T/s.log" | head -1)"
fi

# ── 2) #2861: ein Zeichensatz, drei Stile ───────────────────────────────────
cat > "$T/zeichen.lyx" <<'LYX'
import std.lyxvision.frame;
import std.lyxvision.view;
import std.lyxvision.types;
import std.lyxvision.consts;
import std.lyxvision.drivers;

fn main(): int64 {
  ScreenInit(40, 12);
  ScreenClear();
  // Oben: Fensterrahmen ueber FrameDraw. Unten: DrawBox und eine Trennlinie.
  // Vor #2861 waren das zwei verschiedene Zeichensaetze.
  var f: TFrame := FrameCreate(1, 1, 14, 4);
  FrameDraw(f);
  DrawBox(20, 1, 33, 4);
  DrawTrennlinie(20, 33, 3, GetRahmenStil());
  // Und derselbe Aufbau in ASCII, ueber den Schalter am Treiber.
  SetRahmenStil(rsAscii);
  var f2: TFrame := FrameCreate(1, 6, 14, 4);
  FrameSetStyle(f2, frBox);
  FrameDraw(f2);
  DrawBox(20, 6, 33, 9);
  DrawTrennlinie(20, 33, 8, GetRahmenStil());
  ScreenFlush();
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/zeichen.lyx" -o "$T/zeichen" > "$T/z.log" 2>&1 && [ -x "$T/zeichen" ]; then
  ( ulimit -v 2000000; timeout 20 "$T/zeichen" < /dev/null ) > "$T/z.bin" 2>/dev/null
  python3 -I "$T/render.py" "$T/z.bin" 40 12 > "$T/z.txt"
  # Zeile 1: Rahmen des Frames UND der Box -- beide muessen dieselben Zeichen tragen.
  rahmen=$(sed -n 1p "$T/z.txt" | cut -c1-14)
  box=$(sed -n 1p "$T/z.txt" | cut -c20-33)
  chk "#2861 FrameDraw zeichnet leichte Linien" "┌────────────┐" "$rahmen"
  chk "#2861 DrawBox zeichnet DIESELBEN Zeichen" "┌────────────┐" "$box"
  chk "#2861 Trennlinie mit T-Stuecken" "├────────────┤" "$(sed -n 3p "$T/z.txt" | cut -c20-33)"
  # Der ASCII-Stil: dieselbe Form, andere Zeichen -- und ausschliesslich + - |.
  chk "#2861 Stil rsAscii am Frame"  "+------------+" "$(sed -n 6p "$T/z.txt" | cut -c1-14)"
  chk "#2861 Stil rsAscii an DrawBox" "+------------+" "$(sed -n 6p "$T/z.txt" | cut -c20-33)"
  chk "#2861 Trennlinie in ASCII"     "+------------+" "$(sed -n 8p "$T/z.txt" | cut -c20-33)"
  # Beide Seiten: im ASCII-Bereich darf KEIN Byte ueber 0x7F stehen.
  if sed -n '6,9p' "$T/z.txt" | LC_ALL=C grep -q '[^ -~]'; then
    pr no "#2861 der ASCII-Stil enthaelt Zeichen ausserhalb von ASCII"
  else
    pr ok "#2861 der ASCII-Stil bleibt in ASCII (Terminal ohne UTF-8)"
  fi
  # Und ein unbekannter Stil wird NICHT uebernommen (kein stiller Default).
  cat > "$T/stil.lyx" <<'LYX'
import std.lyxvision.drivers;
import std.lyxvision.types;
import std.lyxvision.consts;
fn main(): int64 {
  SetRahmenStil(rsDouble);
  var a: int64 := GetRahmenStil();
  SetRahmenStil(99);
  var b: int64 := GetRahmenStil();
  PrintLn("STIL " + IntToStr(a) + " " + IntToStr(b));
  return 0;
}
LYX
  if "$LYXC" --std-path="$REPO" "$T/stil.lyx" -o "$T/stil" > "$T/st.log" 2>&1 && [ -x "$T/stil" ]; then
    got=$( ( ulimit -v 2000000; timeout 10 "$T/stil" ) 2>/dev/null | grep -oE 'STIL .*' )
    chk "#2861 unbekannter Stil aendert nichts" "STIL 1 1" "$got"
  else
    pr no "Sonde 'stil' uebersetzt nicht: $(grep -iE 'error' "$T/st.log" | head -1)"
  fi
else
  pr no "Sonde 'zeichen' uebersetzt nicht: $(grep -iE 'error' "$T/z.log" | head -1)"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: ViewWriteStr schneidet am View ab, Rahmenzeichen kommen aus einer Tabelle (#2858, #2861)"
