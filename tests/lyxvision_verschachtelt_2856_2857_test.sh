#!/bin/bash
# #2856: TGroup und TWindow hatten weder HandleKey noch HandleMouse.
# GroupHandleMouse suchte das getroffene Kind und rief v.HandleMouse(...); war
# dieses Kind selbst eine Gruppe oder ein Fenster, landete der Aufruf in der
# leeren Fassung aus TView und das Ereignis war weg. In einer TApplication ist
# der Desktop so ein Kind -- KEIN Steuerelement in einem Fenster war per Maus
# oder Tastatur erreichbar.
#
# #2857: Es gab kein MenuBarHandleMouse und kein HandleMouse auf TMenuBar oder
# TStatusLine, und AppRun schickte Mausereignisse ausschliesslich an
# GroupHandleMouse(app, ...) -- Menueleiste und Statuszeile sind aber KEIN Kind
# der Anwendungsgruppe. Fuer Tasten ruft AppRun MenuBarHandleKey eigens auf
# (#2763), fuer die Maus fehlte der Gegenstueck-Aufruf.
#
# Gemessen wird der WEG, nicht das Bild: welches Kommando kommt an, und wandert
# der Zustand? Beide Seiten -- ein Klick daneben darf das Dropdown NICHT
# oeffnen, und eine Taste ohne Bedeutung muss unbehandelt zurueckkommen.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
chk() { if [ "$2" = "$3" ]; then pr ok "$1 = $3"; else pr no "$1: erwartet '$2', gemessen '$3'"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# ── 1) #2856: zwei Ebenen tief ──────────────────────────────────────────────
cat > "$T/tief.lyx" <<'LYX'
import std.lyxvision.group;
import std.lyxvision.window;
import std.lyxvision.button;
import std.lyxvision.listview;
import std.lyxvision.view;
import std.lyxvision.types;
import std.lyxvision.consts;
import std.lyxvision.drivers;

fn main(): int64 {
  ScreenInit(80, 24);
  var g: TGroup := GroupNew(1, 1, 80, 23);
  var w: TWindow := WindowNew(5, 3, 40, 10, "Fenster");
  var b: TButton := ButtonCreateStd(10, 7, " OK ", cmOK);
  var lv: TListView := ListViewNew(8, 4, 14, 5, lvSingle);
  ListViewAddItem(lv, "eins");
  ListViewAddItem(lv, "zwei");
  ListViewAddItem(lv, "drei");
  GroupInsert(w, lv);
  GroupInsert(w, b);
  GroupInsert(g, w);
  GroupSetCurrent(g, w);

  // Klick auf den Knopf, zwei Ebenen tief (Gruppe -> Fenster -> Knopf)
  var klick: int64 := GroupHandleMouse(g, evMouseDown, 1, 12, 7);
  // Taste an den Knopf, nachdem der Klick ihn fokussiert hat
  var leer: int64 := GroupHandleKey(g, 32);
  // Klick in das Fenster, aber auf kein Kind: behandelt vom Fenster, kein Kommando
  var leerflaeche: int64 := GroupHandleMouse(g, evMouseDown, 1, 40, 11);
  // Klick ausserhalb des Fensters: niemand
  var aussen: int64 := GroupHandleMouse(g, evMouseDown, 1, 70, 20);

  // Tab gehoert dem INNERSTEN Behaeltnis: der Fokus muss im Fenster wandern,
  // nicht in der aeusseren Gruppe.
  GroupSetCurrent(w, lv);
  var tab: int64 := GroupHandleKey(g, kbTab);
  var tabZiel: int64 := 0;
  if (GroupGetCurrent(w) == b) { tabZiel := 1; }
  var tabAussen: int64 := 0;
  if (GroupGetCurrent(g) == w) { tabAussen := 1; }

  // Pfeiltaste zwei Ebenen tief bewegt den Fokus in der Liste
  GroupSetCurrent(w, lv);
  GroupHandleKey(g, kbDown);
  var listenFokus: int64 := ListViewGetFocused(lv);

  Print("\nERG klick=", klick, " leer=", leer, " leerflaeche=", leerflaeche,
        " aussen=", aussen, " tab=", tab, " tabZiel=", tabZiel,
        " tabAussen=", tabAussen, " listenFokus=", listenFokus,
        " cmOK=", cmOK, " cmBehandelt=", cmBehandelt, "\n");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/tief.lyx" -o "$T/tief" > "$T/tief.log" 2>&1 && [ -x "$T/tief" ]; then
  erg=$( ( ulimit -v 2000000; timeout 20 "$T/tief" < /dev/null ) 2>/dev/null \
         | sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' | grep -oE 'ERG .*' | tail -1 )
  w() { printf '%s' "$erg" | grep -oE "$1=[-0-9]+" | tail -1 | sed 's/.*=//'; }
  chk "#2856 Klick zwei Ebenen tief liefert cmOK"   "$(w cmOK)"        "$(w klick)"
  chk "#2856 Leertaste zwei Ebenen tief liefert cmOK" "$(w cmOK)"      "$(w leer)"
  chk "#2856 Pfeil zwei Ebenen tief bewegt den Listenfokus" "1"        "$(w listenFokus)"
  # Beide Seiten: ausserhalb behandelt NIEMAND -- cmValid ist 0.
  chk "#2856 Klick ausserhalb bleibt unbehandelt"   "0"                "$(w aussen)"
  chk "#2856 Klick auf freie Fensterflaeche: behandelt, kein Kommando" "$(w cmBehandelt)" "$(w leerflaeche)"
  chk "#2856 Tab wandert IM Fenster (innerstes Behaeltnis gewinnt)" "1" "$(w tabZiel)"
  chk "#2856 und laesst den Fokus der aeusseren Gruppe stehen" "1"      "$(w tabAussen)"
else
  pr no "Sonde 'tief' uebersetzt nicht: $(grep -iE 'error' "$T/tief.log" | head -1)"
fi

# ── 2) #2857: Menueleiste und Statuszeile mit der Maus ──────────────────────
cat > "$T/leiste.lyx" <<'LYX'
import std.lyxvision.tapplication;
import std.lyxvision.menu;
import std.lyxvision.view;
import std.lyxvision.types;
import std.lyxvision.consts;
import std.lyxvision.drivers;

fn main(): int64 {
  ScreenInit(80, 24);
  var mb: TMenuBar := MenuBarNew(1, 1, 80, 1);
  var datei: TMenu := MenuNew("Datei");
  MenuAddItem(datei, "Aktualisieren", 1000, 0, 0);
  MenuAddSeparator(datei);
  MenuAddItem(datei, "Beenden", cmQuit, 0, 0);
  var hilfe: TMenu := MenuNew("Hilfe");
  MenuAddItem(hilfe, "Info", 1001, 0, 0);
  MenuBarAddMenu(mb, datei);
  MenuBarAddMenu(mb, hilfe);

  // "Datei" steht ab Spalte 2 (MenuBarTitelSpalte), "Hilfe" dahinter.
  var klickTitel: int64 := MenuBarHandleMouse(mb, evMouseDown, 1, 3, 1);
  var offen1: int64 := mb.activeMenu;
  // Zweiter Titel wechselt das Menue
  var klickHilfe: int64 := MenuBarHandleMouse(mb, evMouseDown, 1, 10, 1);
  var offen2: int64 := mb.activeMenu;
  // Derselbe Titel schliesst wieder
  MenuBarHandleMouse(mb, evMouseDown, 1, 10, 1);
  var offen3: int64 := mb.activeMenu;

  // Dropdown: "Datei" oeffnen, dann den Eintrag "Beenden" anklicken. Das
  // Dropdown beginnt in Zeile 2, Eintrag j steht auf 3 + j; der Trenner ist
  // Eintrag 1, "Beenden" also Eintrag 2 in Zeile 5.
  MenuBarHandleMouse(mb, evMouseDown, 1, 3, 1);
  var klickEintrag: int64 := MenuBarHandleMouse(mb, evMouseDown, 1, 5, 5);
  var nachKlick: int64 := mb.activeMenu;

  // Beide Seiten: ein Klick auf den TRENNER liefert kein Kommando, und das
  // Menue bleibt offen.
  MenuBarHandleMouse(mb, evMouseDown, 1, 3, 1);
  var klickTrenner: int64 := MenuBarHandleMouse(mb, evMouseDown, 1, 5, 4);
  var trennerOffen: int64 := mb.activeMenu;

  // Und ein Klick WEIT daneben (Zeile 1, hinter allen Titeln) oeffnet nichts.
  MenuBarCloseMenu(mb);
  var klickDaneben: int64 := MenuBarHandleMouse(mb, evMouseDown, 1, 60, 1);
  var danebenOffen: int64 := mb.activeMenu;

  // Statuszeile: Klick auf das Feld sendet sein Kommando, daneben nicht.
  var sl: TStatusLine := new TStatusLine();
  sl.Init();
  sl.originY := 24;
  StatusLineAddKey(sl, "F2 Zeigen", kbF2, 1000);
  StatusLineAddKey(sl, "F3 Ende", kbF3, cmQuit);
  var slFeld0: int64 := StatusLineFeldSpalte(sl, 0);
  var slFeld1: int64 := StatusLineFeldSpalte(sl, 1);
  var klickFeld0: int64 := sl.HandleMouse(evMouseDown, 1, slFeld0, 24);
  var klickFeld1: int64 := sl.HandleMouse(evMouseDown, 1, slFeld1, 24);
  var klickLuecke: int64 := sl.HandleMouse(evMouseDown, 1, 70, 24);
  var klickZeileFalsch: int64 := sl.HandleMouse(evMouseDown, 1, slFeld0, 20);
  var tasteF3: int64 := StatusLineHandleKey(sl, kbF3);
  var tasteFremd: int64 := StatusLineHandleKey(sl, 65);

  Print("\nERG titel=", klickTitel, " offen1=", offen1, " hilfe=", klickHilfe,
        " offen2=", offen2, " offen3=", offen3,
        " eintrag=", klickEintrag, " nachKlick=", nachKlick,
        " trenner=", klickTrenner, " trennerOffen=", trennerOffen,
        " daneben=", klickDaneben, " danebenOffen=", danebenOffen,
        " feld0=", klickFeld0, " feld1=", klickFeld1,
        " luecke=", klickLuecke, " zeileFalsch=", klickZeileFalsch,
        " tasteF3=", tasteF3, " tasteFremd=", tasteFremd,
        " cmQuit=", cmQuit, "\n");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/leiste.lyx" -o "$T/leiste" > "$T/leiste.log" 2>&1 && [ -x "$T/leiste" ]; then
  erg=$( ( ulimit -v 2000000; timeout 20 "$T/leiste" < /dev/null ) 2>/dev/null \
         | sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' | grep -oE 'ERG .*' | tail -1 )
  w() { printf '%s' "$erg" | grep -oE "$1=[-0-9]+" | tail -1 | sed 's/.*=//'; }
  chk "#2857 Klick auf 'Datei' ist behandelt"        "0"  "$(w titel)"
  chk "#2857 und oeffnet das erste Menue"            "0"  "$(w offen1)"
  chk "#2857 Klick auf 'Hilfe' wechselt das Menue"   "1"  "$(w offen2)"
  chk "#2857 derselbe Titel schliesst wieder"        "-1" "$(w offen3)"
  chk "#2857 Klick auf 'Beenden' liefert cmQuit"     "$(w cmQuit)" "$(w eintrag)"
  chk "#2857 und schliesst das Dropdown"             "-1" "$(w nachKlick)"
  chk "#2857 Klick auf den Trenner liefert kein Kommando" "0" "$(w trenner)"
  chk "#2857 und laesst das Menue offen"             "0"  "$(w trennerOffen)"
  # Beide Seiten (#1823): die richtigen Stellen wirken, die anderen NICHT.
  chk "#2857 Klick neben jeden Titel oeffnet nichts" "-1" "$(w daneben)"
  chk "#2857 und das Menue bleibt geschlossen"       "-1" "$(w danebenOffen)"
  chk "#2857 Klick auf Statuszeilenfeld 0 liefert sein Kommando" "1000" "$(w feld0)"
  chk "#2857 Klick auf Feld 1 liefert cmQuit"        "$(w cmQuit)" "$(w feld1)"
  chk "#2857 Klick in die Luecke dahinter: nichts"   "0"  "$(w luecke)"
  chk "#2857 Klick in einer anderen Zeile: nichts"   "0"  "$(w zeileFalsch)"
  chk "#2857 Taste F3 der Statuszeile liefert cmQuit" "$(w cmQuit)" "$(w tasteF3)"
  chk "#2857 fremde Taste bleibt unbehandelt"        "0"  "$(w tasteFremd)"
else
  pr no "Sonde 'leiste' uebersetzt nicht: $(grep -iE 'error' "$T/leiste.log" | head -1)"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Tasten und Maus erreichen verschachtelte Views, Menueleiste und Statuszeile (#2856, #2857)"
