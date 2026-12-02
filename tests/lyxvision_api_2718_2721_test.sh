#!/bin/bash
# #2718: std.lyxvision.menu und std.lyxvision.tapplication exportierten BEIDE
# einen Typ TMenuBar und beide ein MenuBarAddMenu -- mit unvereinbaren
# Signaturen. Die 20 Units der Bibliothek waren damit nicht gemeinsam
# importierbar; der Fehler trat beim bloessen Import auf.
#
# #2721: ViewCreate nahm Eckpunkte, waehrend jeder andere Konstruktor Breite
# und Hoehe nimmt. examples/lyxvision/hello_lyxvision.lyx uebergab Breite und
# Hoehe -- aus 40x12 wurde still 35x8.
#
# Nicht an der Ablehnungsmeldung festmachen: ein Test, der `mehrdeutiges
# Symbol` als Nachweis nimmt, wird rot sobald die Luecke zugeht. Gemessen wird,
# dass ein Programm mit allen 20 Units UEBERSETZT UND LAEUFT, und dass die
# Groessen die gerechneten Werte tragen.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# ── #2718: alle 20 Units gemeinsam
UNITS="types consts view group window dialog frame button cluster inputline
       listview statictext staticline menu app tapplication terminal textdevice
       drivers main"
{
  for u in $UNITS; do echo "import std.lyxvision.$u;"; done
  echo 'fn main(): int64 { PrintLn(GetVersion()); return 0; }'
} > "$T/alle.lyx"

anzahl=$(printf '%s\n' $UNITS | wc -l)
if "$LYXC" --std-path="$REPO" "$T/alle.lyx" -o "$T/alle" > "$T/alle.log" 2>&1 && [ -x "$T/alle" ]; then
  out=$( ( ulimit -v 2000000; timeout 10 "$T/alle" ) 2>/dev/null )
  if [ -n "$out" ]; then
    pr ok "alle $anzahl Units gemeinsam importierbar, Programm laeuft (GetVersion -> $out)"
  else
    pr no "uebersetzt, aber das Programm gibt nichts aus"
  fi
else
  pr no "alle $anzahl Units gemeinsam: $(grep -iE 'error' "$T/alle.log" | head -1)"
fi

# Gegenprobe: genau das Paar aus der Meldung, einzeln. Vorher scheiterte schon
# dieser Import.
cat > "$T/paar.lyx" <<'LYX'
import std.lyxvision.menu;
import std.lyxvision.tapplication;
fn main(): int64 { return 0; }
LYX
if "$LYXC" --std-path="$REPO" "$T/paar.lyx" -o "$T/paar" > "$T/paar.log" 2>&1; then
  pr ok "menu und tapplication gemeinsam importierbar"
else
  pr no "menu + tapplication: $(grep -iE 'error' "$T/paar.log" | head -1)"
fi

# Es darf nur EINE TMenuBar geben. Zwei Definitionen waeren der Doppelentwurf,
# den #2718 beschreibt -- umbenannt behoben waere die Kollision, nicht die Sache.
n=$(grep -c "^pub type TMenuBar" std/lyxvision/*.lyx | awk -F: '{s+=$2} END {print s}')
if [ "$n" = 1 ]; then
  pr ok "genau eine TMenuBar in der Bibliothek"
else
  pr no "$n Definitionen von TMenuBar -- der Doppelentwurf ist noch da"
fi

# ── #2721: Konstruktoren tragen dieselbe Bedeutung
cat > "$T/geo.lyx" <<'LYX'
import std.lyxvision.view;
import std.lyxvision.frame;
import std.lyxvision.listview;
import std.lyxvision.terminal;
import std.lyxvision.types;
import std.lyxvision.consts;

fn main(): int64 {
  var v: TView := ViewCreate(1, 1, 6, 3);
  Print("VIEW ", v.sizeX, " ", v.sizeY, "\n");

  // Gegenprobe: dieselben vier Zahlen bei den anderen Konstruktoren muessen
  // dieselben Maße ergeben -- das war der Kern der Meldung.
  var f: TFrame := FrameCreate(1, 1, 6, 3);
  Print("FRAME ", f.sizeX, " ", f.sizeY, "\n");
  var lv: TListView := ListViewNew(1, 1, 6, 3, 0);
  Print("LIST ", lv.sizeX, " ", lv.sizeY, "\n");
  var t: TTerminal := TerminalCreate(1, 1, 6, 3);
  Print("TERM ", t.sizeX, " ", t.sizeY, "\n");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/geo.lyx" -o "$T/geo" > "$T/geo.log" 2>&1 && [ -x "$T/geo" ]; then
  ( ulimit -v 2000000; timeout 10 "$T/geo" ) > "$T/geo.out" 2>/dev/null
  g() { sed -n "s/^$1 //p" "$T/geo.out" | tail -1; }
  for marke in VIEW FRAME LIST TERM; do
    got=$(g "$marke")
    if [ "$got" = "6 3" ]; then
      pr ok "$marke (1,1,6,3) ergibt 6x3"
    else
      pr no "$marke: erwartet '6 3', gemessen '$got'"
    fi
  done
else
  pr no "Geometrie-Sonde: $(grep -iE 'error' "$T/geo.log" | head -1)"
fi

# ViewCreateRect ist neu. Die Pruefung steht ABSICHTLICH in einer eigenen
# Sonde: in derselben wie oben haette sie den Lauf gegen den Vorgaengerstand
# schon beim Uebersetzen scheitern lassen, und ein Test, der am fehlenden
# Symbol rot wird, sagt nichts ueber Werte aus.
cat > "$T/rect.lyx" <<'LYX'
import std.lyxvision.view;
import std.lyxvision.types;
fn main(): int64 {
  var r: TRect := RectFromCoords(1, 1, 7, 4);
  var v: TView := ViewCreateRect(r);
  Print("RECT ", v.sizeX, " ", v.sizeY, "\n");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/rect.lyx" -o "$T/rect" > "$T/rect.log" 2>&1 && [ -x "$T/rect" ]; then
  got=$( ( ulimit -v 2000000; timeout 10 "$T/rect" ) 2>/dev/null | sed -n 's/^RECT //p' | tail -1 )
  if [ "$got" = "6 3" ]; then
    pr ok "ViewCreateRect(1,1..7,4) ergibt 6x3 (eckenbasiert, mit Namen)"
  else
    pr no "ViewCreateRect: erwartet '6 3', gemessen '$got'"
  fi
else
  pr no "ViewCreateRect fehlt oder uebersetzt nicht: $(grep -iE 'error' "$T/rect.log" | head -1)"
fi

# Das Beispiel aus der Meldung: 40x12 waren gemeint.
if grep -q "ViewCreate(5, 4, 40, 12)" examples/lyxvision/hello_lyxvision.lyx; then
  pr ok "hello_lyxvision.lyx uebergibt weiterhin 40x12 (jetzt als Breite/Hoehe gedeutet)"
else
  pr no "hello_lyxvision.lyx: der Aufruf hat sich veraendert -- Erwartung pruefen"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: eine TMenuBar, alle Units gemeinsam importierbar, Konstruktoren nehmen Breite und Hoehe (#2718, #2721)"
