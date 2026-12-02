#!/bin/bash
# #2741  TInputLine hatte kein Textfeld. dataPtr wurde in Init auf 0 gesetzt und
#        danach nirgends belegt, beschrieben oder gelesen; ProcessKey verschob
#        nur curPos und gab Magiezahlen zurueck, das getippte Zeichen ging
#        verloren. Eine Eingabezeile, die nichts speichert, ist keine.
#
# #2742  ListViewAddItem nahm ab dem 17. Eintrag stillschweigend nichts mehr an,
#        MenuAddItem und MenuAddSeparator ab dem 9., MenuBarAddMenu ab dem 6.
#        (die letzte Stelle nennt die Meldung nicht -- gefunden beim Fix). Der
#        Aufrufer bekam in allen Faellen dasselbe Objekt zurueck wie bei Erfolg.
#
# Gemessen wird der INHALT, nicht die Anzahl allein: eine Liste, die 21 Mal
# "irgendwas" enthaelt, waere auch von einer kaputten Tabelle erfuellt.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/w.lyx" <<'LYX'
import std.lyxvision.inputline;
import std.lyxvision.listview;
import std.lyxvision.menu;
import std.lyxvision.view;
import std.lyxvision.types;
import std.lyxvision.consts;
import std.lyxvision.drivers;

fn main(): int64 {
  // ── #2741
  var il: TInputLine := InputLineCreate(1, 1, 16);
  il := InputLineSetText(il, "Hallo");
  Print("SETTEXT ", InputLineGetText(il), "\n");
  Print("LEN ", InputLineGetLength(il), "\n");
  InputLineProcessKey(il, 33);
  Print("ANHAENGEN ", InputLineGetText(il), "\n");
  InputLineSetCurPos(il, 0);
  InputLineProcessKey(il, 62);
  Print("EINFUEGEN ", InputLineGetText(il), "\n");
  InputLineProcessKey(il, kbEnd);
  InputLineProcessKey(il, kbBackSp);
  Print("BACKSPACE ", InputLineGetText(il), "\n");
  InputLineSetCurPos(il, 0);
  InputLineProcessKey(il, kbDel);
  Print("ENTFERNEN ", InputLineGetText(il), "\n");
  InputLineSetCurPos(il, 999);
  Print("MARKE_GEKLEMMT ", il.curPos, "\n");
  var voll: TInputLine := InputLineCreate(1, 1, 3);
  voll := InputLineSetText(voll, "abc");
  Print("VOLL_R ", InputLineInsertChar(voll, 100), "\n");
  Print("VOLL_TEXT ", InputLineGetText(voll), "\n");
  var leer: TInputLine := InputLineCreate(1, 1, 8);
  Print("LEER_LEN ", InputLineGetLength(leer), "\n");
  Print("UNBEHANDELT ", InputLineProcessKey(il, kbF5), " ", cmValid, "\n");

  var lv: TListView := ListViewNew(1, 1, 10, 6, 0);
  lv := ListViewAddItem(lv, "erster");
  var i: int64 := 0;
  while (i < 19) { lv := ListViewAddItem(lv, "fuell"); i += 1; }
  lv := ListViewAddItem(lv, "letzter");
  Print("LISTE_0 ", ListViewGetItemText(lv, 0), "\n");
  Print("LISTE_20 ", ListViewGetItemText(lv, 20), "\n");
  Print("LISTE_AUSSEN [", ListViewGetItemText(lv, 99), "]\n");
  return 0;
}
LYX

# Die Container stehen in einer EIGENEN Sonde: sie benutzt nur Funktionen, die
# es vorher schon gab (ListViewAddItem, MenuAddItem, MenuBarAddMenu, die
# Zaehlerfelder), und scheitert gegen den Vorgaengerstand deshalb am WERT --
# 16 statt 21, 8 statt 13, 5 statt 7. In derselben Sonde wie die Eingabezeile
# waere sie am fehlenden Symbol InputLineGetText gescheitert, und ein Test, der
# daran rot wird, sagt nichts ueber Werte aus.
cat > "$T/c.lyx" <<'LYX'
import std.lyxvision.listview;
import std.lyxvision.menu;
import std.lyxvision.view;
import std.lyxvision.types;
import std.lyxvision.consts;
import std.lyxvision.drivers;

fn main(): int64 {
  var lv: TListView := ListViewNew(1, 1, 10, 6, 0);
  lv := ListViewAddItem(lv, "erster");
  var i: int64 := 0;
  while (i < 19) { lv := ListViewAddItem(lv, "fuell"); i += 1; }
  lv := ListViewAddItem(lv, "letzter");
  Print("LISTE_N ", ListViewGetCount(lv), "\n");

  var m: TMenu := MenuNew("File");
  m := MenuAddItem(m, "erster", cmOK, 0, 0);
  var j: int64 := 0;
  while (j < 10) { m := MenuAddItem(m, "fuell", cmOK, 0, 0); j += 1; }
  m := MenuAddSeparator(m);
  m := MenuAddItem(m, "letzter", cmCancel, kbF3, 0);
  Print("MENU_N ", m.items, "\n");

  var mb: TMenuBar := MenuBarNew(1, 1, 40, 1);
  var k: int64 := 0;
  while (k < 7) { mb := MenuBarAddMenu(mb, MenuNew("M")); k += 1; }
  Print("LEISTE_N ", mb.menus, "\n");
  return 0;
}
LYX
# Scheitert diese Sonde, laeuft die Suite WEITER -- die Container-Sonde unten
# benutzt nur alte Funktionen und liefert dann ihre Werte. Ein `exit 1` hier
# haette den aussagekraeftigen Teil gegen den Vorgaengerstand verschluckt.
: > "$T/w.out"
if "$LYXC" --std-path="$REPO" "$T/w.lyx" -o "$T/w" > "$T/w.log" 2>&1 && [ -x "$T/w" ]; then
  ( ulimit -v 2000000; timeout 15 "$T/w" ) 2>/dev/null | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' > "$T/w.out"
else
  pr no "Eingabezeilen-Sonde uebersetzt nicht: $(grep -iE 'error' "$T/w.log" | head -1)"
fi
v() { sed -n "s/^$1 //p" "$T/w.out" | tail -1; }
chk() { if [ "$2" = "$3" ]; then pr ok "$1 = $3"; else pr no "$1: erwartet '$2', gemessen '$3'"; fi; }

# #2741 -- jeder Schritt am INHALT
chk "SetText speichert"            "Hallo"   "$(v SETTEXT)"
chk "Laenge"                       "5"       "$(v LEN)"
chk "Zeichen am Ende anhaengen"    "Hallo!"  "$(v ANHAENGEN)"
chk "Zeichen am Anfang einfuegen"  ">Hallo!" "$(v EINFUEGEN)"
chk "Backspace loescht davor"      ">Hallo"  "$(v BACKSPACE)"
chk "Entfernen loescht darunter"   "Hallo"   "$(v ENTFERNEN)"
# Die Einfuegemarke darf nicht hinter den TEXT zeigen. Vorher wurde auf
# bufferSize - 1 geklemmt, also auf das Ende des PUFFERS (255 bei leerem Text).
chk "Einfuegemarke auf Textlaenge geklemmt" "5" "$(v MARKE_GEKLEMMT)"
# Beide Seiten: ein voller Puffer meldet 0 statt still zu verwerfen.
chk "voller Puffer meldet 0"       "0"       "$(v VOLL_R)"
chk "voller Puffer unveraendert"   "abc"     "$(v VOLL_TEXT)"
chk "neue Zeile ist leer"          "0"       "$(v LEER_LEN)"
# Eine Taste ohne Bedeutung muss cmValid melden, damit die Verteilstelle aus
# #2716 sie weitergeben kann.
got=$(v UNBEHANDELT); a=${got%% *}; b=${got##* }
if [ -n "$got" ] && [ "$a" = "$b" ]; then pr ok "unbehandelte Taste meldet cmValid ($a)"
else pr no "unbehandelte Taste: '$got' (beide Zahlen muessten gleich sein)"; fi

# #2742 -- die Zaehler, aus der eigenen Sonde
if "$LYXC" --std-path="$REPO" "$T/c.lyx" -o "$T/c" > "$T/c.log" 2>&1 && [ -x "$T/c" ]; then
  ( ulimit -v 2000000; timeout 15 "$T/c" ) 2>/dev/null | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' > "$T/c.out"
  cv() { sed -n "s/^$1 //p" "$T/c.out" | tail -1; }
  chk "Liste nimmt 21 Eintraege"   "21" "$(cv LISTE_N)"
  chk "Menue nimmt 13 Eintraege"   "13" "$(cv MENU_N)"
  chk "Menueleiste nimmt 7 Menues" "7"  "$(cv LEISTE_N)"
else
  pr no "Container-Sonde uebersetzt nicht: $(grep -iE 'error' "$T/c.log" | head -1)"
fi

# Inhalt nach dem Wachsen -- braucht den neuen Lesezugriff und steht deshalb
# bei der Eingabezeile.
chk "erster Eintrag erhalten"       "erster"  "$(v LISTE_0)"
chk "Eintrag 21 erhalten"           "letzter" "$(v LISTE_20)"
chk "Zugriff ausserhalb gibt leer"  "[]"      "$(v LISTE_AUSSEN)"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Eingabezeile speichert Text, Liste und Menues haben keine stille Grenze (#2741, #2742)"
