#!/bin/bash
# #2859: Fenster liessen sich nicht bedienen, nur anzeigen. An Fensterbefehlen
# gab es WindowZoom und WindowIsZoomed -- kein Verschieben, keine
# Groessenaenderung, kein Schliessen, kein Ziehen am Rahmen, keine Reihenfolge.
# Der Rahmen hatte weder Schliess- noch Zoomfeld, und es gab keinen Zustand
# fuer ein laufendes Ziehen. Eine fehlende Ebene, kein Rechenfehler.
#
# Gemessen wird am BILD: nach dem Verschieben muss die alte Stelle den
# Desktop zeigen und nicht Reste des Rahmens -- und der INHALT muss mitgewandert
# sein, denn die Kinder tragen absolute Koordinaten.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
chk() { if [ "$2" = "$3" ]; then pr ok "$1 = '$3'"; else pr no "$1: erwartet '$2', gemessen '$3'"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/render.py" <<'PY'
import sys, re
roh = open(sys.argv[1], "rb").read().decode("utf-8", "replace")
breite, hoehe = int(sys.argv[2]), int(sys.argv[3])
marke = sys.argv[4] if len(sys.argv) > 4 else None
if marke:                                  # nur das Bild NACH der Marke
    i = roh.rfind(marke)
    if i >= 0:
        roh = roh[i + len(marke):]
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
    if c in "\n\r":
        i += 1
        continue
    if 1 <= x <= breite and 1 <= y <= hoehe:
        bild[y - 1][x - 1] = c
    x += 1
    i += 1
for z in bild:
    print("".join(z))
PY

# ── 1) Zustand: Verschieben, Groesse, Schliessen, Reihenfolge ───────────────
cat > "$T/zustand.lyx" <<'LYX'
import std.lyxvision.group;
import std.lyxvision.window;
import std.lyxvision.button;
import std.lyxvision.view;
import std.lyxvision.types;
import std.lyxvision.consts;
import std.lyxvision.drivers;

fn main(): int64 {
  ScreenInit(80, 24);
  SetScreenSize(80, 24);
  var desk: TGroup := GroupNew(1, 2, 80, 22);
  var w1: TWindow := WindowNew(5, 3, 30, 8, "Eins");
  var w2: TWindow := WindowNew(20, 6, 30, 8, "Zwei");
  var b: TButton := ButtonCreateStd(8, 5, " OK ", cmOK);
  GroupInsert(w1, b);
  GroupInsert(desk, w1);
  GroupInsert(desk, w2);

  // Ziehen: Druck auf die Titelzeile, Bewegung, Loslassen.
  var d1: int64 := GroupHandleMouse(desk, evMouseDown, 1, 15, 3);
  var zieht: int64 := 0;
  if (w1.ZiehtGerade()) { zieht := 1; }
  GroupHandleMouse(desk, evMouseMove, 1, 25, 9);
  var nx: int64 := w1.originX;
  var ny: int64 := w1.originY;
  // Der Knopf muss MITGEWANDERT sein: er stand auf (8,5), die Verschiebung
  // betraegt +10/+6.
  var bx: int64 := b.originX;
  var by: int64 := b.originY;
  GroupHandleMouse(desk, evMouseUp, 1, 25, 9);
  var ziehtDanach: int64 := 0;
  if (w1.ZiehtGerade()) { ziehtDanach := 1; }

  // Groesse: Druck auf die untere rechte Ecke, dann ziehen.
  var ex: int64 := w1.originX + w1.sizeX - 1;
  var ey: int64 := w1.originY + w1.sizeY - 1;
  GroupHandleMouse(desk, evMouseDown, 1, ex, ey);
  GroupHandleMouse(desk, evMouseMove, 1, ex + 5, ey + 2);
  var nw: int64 := w1.sizeX;
  var nh: int64 := w1.sizeY;
  GroupHandleMouse(desk, evMouseUp, 1, ex + 5, ey + 2);

  // Untergrenze: eine Groesse unter wMinBreite/wMinHoehe wird geklemmt.
  WindowResizeTo(w1, 2, 1);
  var kw: int64 := w1.sizeX;
  var kh: int64 := w1.sizeY;

  // Reihenfolge: w2 liegt oben (zuletzt eingehaengt). Ein Klick auf w1 holt es
  // nach vorne -- also an das ENDE der Kinderkette, denn dort wird zuletzt
  // gezeichnet.
  WindowMoveTo(w1, 5, 3);
  WindowResizeTo(w1, 30, 8);
  // Ausgangslage herstellen: w2 oben. Die Klicks oben haben w1 schon einmal
  // nach vorne geholt -- die Messung braucht einen bekannten Stand, sonst
  // misst sie die Vorgeschichte.
  GroupBringToFront(desk, w2);
  var obenVor: int64 := 0;
  if (desk.lastChild == w2) { obenVor := 1; }
  GroupHandleMouse(desk, evMouseDown, 1, 7, 4);
  GroupHandleMouse(desk, evMouseUp, 1, 7, 4);
  var obenNach: int64 := 0;
  if (desk.lastChild == w1) { obenNach := 1; }

  // Schliessfeld und Zoomfeld.
  var sx: int64 := WindowSchliessSpalte(w1);
  var zx: int64 := WindowZoomSpalte(w1);
  var rZoom: int64 := GroupHandleMouse(desk, evMouseDown, 1, zx, w1.originY);
  var gezoomt: int64 := 0;
  if (WindowIsZoomed(w1)) { gezoomt := 1; }
  var zoomBreite: int64 := w1.sizeX;
  GroupHandleMouse(desk, evMouseDown, 1, WindowZoomSpalte(w1), w1.originY);
  var zurueck: int64 := w1.sizeX;
  var rZu: int64 := GroupHandleMouse(desk, evMouseDown, 1, WindowSchliessSpalte(w1),
                                     w1.originY);
  var istZu: int64 := 0;
  if (WindowIstGeschlossen(w1)) { istZu := 1; }

  // Ein Fenster OHNE die Bits hat die Felder nicht: der Klick darf dann weder
  // schliessen noch zoomen (beide Seiten messen).
  var w3: TWindow := WindowNew(5, 3, 30, 8, "Ohne");
  WindowSetFlags(w3, 0);
  GroupInsert(desk, w3);
  var rOhne: int64 := w3.HandleMouse(evMouseDown, 1, WindowSchliessSpalte(w3), 3);
  var ohneZu: int64 := 0;
  if (WindowIstGeschlossen(w3)) { ohneZu := 1; }
  var rOhneZieh: int64 := w3.HandleMouse(evMouseDown, 1, 15, 3);
  var ohneZieht: int64 := 0;
  if (w3.ZiehtGerade()) { ohneZieht := 1; }

  // Tastatur: Strg-F5 schaltet den Modus, Pfeile verschieben, Shift+Pfeil
  // aendert die Groesse. Ohne Modus geht der Pfeil an den INHALT.
  var w4: TWindow := WindowNew(10, 5, 30, 8, "Tasten");
  var vorModusX: int64 := w4.originX;
  w4.HandleKey(kbRight);
  var ohneModusX: int64 := w4.originX;
  w4.HandleKey(kbCtrlF5);
  w4.HandleKey(kbRight);
  w4.HandleKey(kbDown);
  var modusX: int64 := w4.originX;
  var modusY: int64 := w4.originY;
  w4.HandleKey(kbShiftRight);
  var modusW: int64 := w4.sizeX;
  w4.HandleKey(kbEsc);
  w4.HandleKey(kbRight);
  var nachModusX: int64 := w4.originX;

  Print("\nERG d1=", d1, " zieht=", zieht, " nx=", nx, " ny=", ny,
        " bx=", bx, " by=", by, " ziehtDanach=", ziehtDanach,
        " nw=", nw, " nh=", nh, " kw=", kw, " kh=", kh,
        " obenVor=", obenVor, " obenNach=", obenNach,
        " rZoom=", rZoom, " gezoomt=", gezoomt, " zoomBreite=", zoomBreite,
        " zurueck=", zurueck, " rZu=", rZu, " istZu=", istZu,
        " rOhne=", rOhne, " ohneZu=", ohneZu, " ohneZieht=", ohneZieht,
        " vorModusX=", vorModusX, " ohneModusX=", ohneModusX,
        " modusX=", modusX, " modusY=", modusY, " modusW=", modusW,
        " nachModusX=", nachModusX,
        " cmClose=", cmClose, " cmZoom=", cmZoom, " cmBehandelt=", cmBehandelt, "\n");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/zustand.lyx" -o "$T/zustand" > "$T/z.log" 2>&1 && [ -x "$T/zustand" ]; then
  erg=$( ( ulimit -v 2000000; timeout 20 "$T/zustand" < /dev/null ) 2>/dev/null \
         | sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' | grep -oE 'ERG .*' | tail -1 )
  w() { printf '%s' "$erg" | grep -oE "$1=[-0-9]+" | tail -1 | sed 's/.*=//'; }
  chk "#2859 Druck auf die Titelzeile ist behandelt" "$(w cmBehandelt)" "$(w d1)"
  chk "#2859 und beginnt das Ziehen"                 "1"  "$(w zieht)"
  chk "#2859 Bewegung verschiebt das Fenster (x)"     "15" "$(w nx)"
  chk "#2859 Bewegung verschiebt das Fenster (y)"     "9"  "$(w ny)"
  chk "#2859 der INHALT wandert mit (x)"              "18" "$(w bx)"
  chk "#2859 der INHALT wandert mit (y)"              "11" "$(w by)"
  chk "#2859 Loslassen beendet das Ziehen"            "0"  "$(w ziehtDanach)"
  chk "#2859 Ecke ziehen aendert die Breite"          "35" "$(w nw)"
  chk "#2859 Ecke ziehen aendert die Hoehe"           "10" "$(w nh)"
  chk "#2859 Groesse wird an wMinBreite geklemmt"     "12" "$(w kw)"
  chk "#2859 Groesse wird an wMinHoehe geklemmt"      "3"  "$(w kh)"
  chk "#2859 vorher liegt das zweite Fenster oben"    "1"  "$(w obenVor)"
  chk "#2859 ein Klick holt das erste nach vorne"     "1"  "$(w obenNach)"
  chk "#2859 Klick auf das Zoomfeld liefert cmZoom"   "$(w cmZoom)" "$(w rZoom)"
  chk "#2859 und zoomt"                               "1"  "$(w gezoomt)"
  chk "#2859 gezoomt auf die ganze Breite"            "80" "$(w zoomBreite)"
  chk "#2859 zweiter Klick nimmt die alte Breite"     "30" "$(w zurueck)"
  chk "#2859 Klick auf das Schliessfeld liefert cmClose" "$(w cmClose)" "$(w rZu)"
  chk "#2859 und merkt sich das Schliessen"           "1"  "$(w istZu)"
  # Beide Seiten: ohne die Bits gibt es die Felder NICHT.
  chk "#2859 ohne wfSchliessen kein Kommando"         "$(w cmBehandelt)" "$(w rOhne)"
  chk "#2859 ohne wfSchliessen bleibt das Fenster offen" "0" "$(w ohneZu)"
  chk "#2859 ohne wfVerschieben kein Ziehen"          "0"  "$(w ohneZieht)"
  chk "#2859 ohne Modus laesst der Pfeil das Fenster stehen" "$(w vorModusX)" "$(w ohneModusX)"
  chk "#2859 im Modus verschiebt der Pfeil (x)"       "11" "$(w modusX)"
  chk "#2859 im Modus verschiebt der Pfeil (y)"       "6"  "$(w modusY)"
  chk "#2859 Shift+Pfeil aendert die Groesse"         "31" "$(w modusW)"
  chk "#2859 ESC verlaesst den Modus wieder"          "11" "$(w nachModusX)"
else
  pr no "Sonde 'zustand' uebersetzt nicht: $(grep -iE 'error' "$T/z.log" | head -1)"
fi

# ── 2) Am BILD: die alte Stelle ist frei, Bedienfelder stehen im Rahmen ─────
cat > "$T/bild.lyx" <<'LYX'
import std.lyxvision.group;
import std.lyxvision.window;
import std.lyxvision.view;
import std.lyxvision.types;
import std.lyxvision.consts;
import std.lyxvision.drivers;

fn main(): int64 {
  ScreenInit(80, 24);
  SetScreenSize(80, 24);
  var desk: TGroup := GroupNew(1, 1, 80, 24);
  var w: TWindow := WindowNew(5, 3, 30, 8, "Eins");
  GroupInsert(desk, w);
  GroupDraw(desk);
  ScreenFlush();
  PrintStr("<<VORHER>>");
  // Verschieben und das Bild NEU aufbauen -- der Desktop zeichnet sich selbst
  // samt Fenstern, die alte Stelle muss danach leer sein.
  WindowMoveTo(w, 40, 12);
  GroupDraw(desk);
  ScreenFlush();
  PrintStr("<<NACHHER>>");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/bild.lyx" -o "$T/bild" > "$T/b.log" 2>&1 && [ -x "$T/bild" ]; then
  ( ulimit -v 2000000; timeout 20 "$T/bild" < /dev/null ) > "$T/b.bin" 2>/dev/null
  python3 -I "$T/render.py" "$T/b.bin" 80 24 '<<VORHER>>' > "$T/nach.txt"
  # Alte Stelle: Zeile 3, Spalten 5..34 trugen den Rahmen. Jetzt muss dort
  # Desktop stehen -- gemessen am WERT der Zelle, nicht an "irgendwas steht da".
  alt=$(sed -n 3p "$T/nach.txt" | cut -c5-34)
  chk "#2859 die alte Stelle zeigt keinen Rahmen mehr" "                              " "$alt"
  # Neue Stelle: Zeile 12 ab Spalte 40 traegt den Rahmen samt Bedienfeldern.
  neu=$(sed -n 12p "$T/nach.txt" | cut -c40-69)
  case "$neu" in
    "┌[x]"*) pr ok "#2859 der Rahmen steht an der neuen Stelle, mit Schliessfeld: '$neu'" ;;
    *) pr no "#2859 neue Stelle: '$neu'" ;;
  esac
  case "$neu" in
    *"[+]┐") pr ok "#2859 und mit Zoomfeld am rechten Ende" ;;
    *) pr no "#2859 Zoomfeld fehlt: '$neu'" ;;
  esac
else
  pr no "Sonde 'bild' uebersetzt nicht: $(grep -iE 'error' "$T/b.log" | head -1)"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Fenster verschieben, Groesse aendern, schliessen, zoomen und nach vorne holen (#2859)"
