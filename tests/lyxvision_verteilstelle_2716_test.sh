#!/bin/bash
# #2716: Die Widgets brachten ihre Tastenlogik mit (ListViewHandleKey,
# MenuBarHandleKey, InputLineProcessKey, ClusterPressButton), aber keine
# Ereignisschleife rief sie auf -- es gab keine Stelle, an der ein Ereignis auf
# den fokussierten View getroffen haette. Die fehlende Ebene, nicht ein
# Rechenfehler.
#
# Geprueft wird der ZUSTAND nach der Taste, nicht das Bild: wandert der Fokus?
# Ein Test, der nur prueft, dass gezeichnet wird, waere vor dem Fix gruen
# gewesen -- gezeichnet hat es immer.
#
# Beide Seiten: eine Taste ohne Bedeutung darf den Zustand NICHT veraendern und
# muss als "nicht behandelt" (cmValid) zurueckkommen, sonst verschluckt die
# Verteilstelle Tasten, die die Schleife noch braucht.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/sonde.lyx" <<'LYX'
import std.lyxvision.group;
import std.lyxvision.listview;
import std.lyxvision.button;
import std.lyxvision.view;
import std.lyxvision.types;
import std.lyxvision.consts;
import std.lyxvision.drivers;

fn main(): int64 {
  var g: TGroup := GroupNew(1, 1, 40, 10);
  var lv: TListView := ListViewNew(1, 1, 12, 6, 0);
  lv := ListViewAddItem(lv, "eins");
  lv := ListViewAddItem(lv, "zwei");
  lv := ListViewAddItem(lv, "drei");
  var btn: TButton := ButtonCreateStd(20, 2, "OK", cmOK);
  GroupInsert(g, lv);
  GroupInsert(g, btn);
  GroupSetCurrent(g, lv);

  Print("F0 ", ListViewGetFocused(lv), "\n");
  GroupHandleKey(g, kbDown);
  Print("F1 ", ListViewGetFocused(lv), "\n");
  GroupHandleKey(g, kbDown);
  Print("F2 ", ListViewGetFocused(lv), "\n");
  GroupHandleKey(g, kbUp);
  Print("F3 ", ListViewGetFocused(lv), "\n");
  GroupHandleKey(g, kbHome);
  Print("F4 ", ListViewGetFocused(lv), "\n");
  GroupHandleKey(g, kbEnd);
  Print("F5 ", ListViewGetFocused(lv), "\n");

  // Taste ohne Bedeutung: Rueckgabe cmValid, Zustand unveraendert
  var r1: int64 := GroupHandleKey(g, 65);
  Print("R_BUCHSTABE ", r1, " ", ListViewGetFocused(lv), "\n");

  // Klick setzt den Fokus auf die getroffene Zeile (Rahmen = erste Zeile)
  GroupHandleMouse(g, evMouseDown, 1, 3, 2);
  Print("M_Y2 ", ListViewGetFocused(lv), "\n");
  GroupHandleMouse(g, evMouseDown, 1, 3, 4);
  Print("M_Y4 ", ListViewGetFocused(lv), "\n");

  // Klick ausserhalb jedes Kindes: niemand behandelt, Zustand bleibt
  var r2: int64 := GroupHandleMouse(g, evMouseDown, 1, 39, 10);
  Print("M_AUSSEN ", r2, " ", ListViewGetFocused(lv), "\n");

  // Klick auf die Schaltflaeche liefert ihr Kommando
  var r3: int64 := GroupHandleMouse(g, evMouseDown, 1, 21, 2);
  Print("M_BUTTON ", r3, " ", cmOK, "\n");

  // Tab wechselt den Fokus innerhalb der Gruppe
  GroupSetCurrent(g, lv);
  var r4: int64 := GroupHandleKey(g, kbTab);
  var c1: int64 := 0;
  if (GroupGetCurrent(g) == btn) { c1 := 1; }
  Print("TAB ", r4, " ", c1, "\n");

  // Enter auf der Schaltflaeche loest ihr Kommando aus
  var r5: int64 := GroupHandleKey(g, kbEnter);
  Print("ENTER ", r5, " ", cmOK, "\n");
  return 0;
}
LYX
"$LYXC" --std-path="$REPO" "$T/sonde.lyx" -o "$T/sonde" > "$T/build.log" 2>&1
if [ ! -x "$T/sonde" ]; then
  echo "FAIL Sonde uebersetzt nicht:"; grep -iE 'error' "$T/build.log" | head -3; echo "--- 0 PASS, 1 FAIL"; exit 1
fi

# Die Sonde zeichnet zwischendurch; ANSI entfernen und nur die Marken lesen.
( ulimit -v 2000000; timeout 15 "$T/sonde" ) 2>/dev/null \
  | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' > "$T/raw.txt"
m() { grep -oE "(^|[^A-Z_])$1 [0-9]+( [0-9]+)?" "$T/raw.txt" | tail -1 | sed "s/.*$1 //"; }

chk() { # name erwartet gemessen
  if [ "$2" = "$3" ]; then pr ok "$1 = $3"; else pr no "$1: erwartet '$2', gemessen '$3'"; fi
}

chk "Fokus am Anfang"          "0" "$(m F0)"
chk "kbDown bewegt den Fokus"  "1" "$(m F1)"
chk "kbDown nochmal"           "2" "$(m F2)"
chk "kbUp bewegt zurueck"      "1" "$(m F3)"
chk "kbHome springt nach oben" "0" "$(m F4)"
chk "kbEnd springt nach unten" "2" "$(m F5)"

# cmValid ist 0: nicht behandelt. Der Fokus darf sich nicht bewegt haben.
chk "Buchstabe: nicht behandelt, Fokus unveraendert" "0 2" "$(m R_BUCHSTABE)"

chk "Klick Zeile y=2 setzt Fokus 0" "0" "$(m M_Y2)"
chk "Klick Zeile y=4 setzt Fokus 2" "2" "$(m M_Y4)"
chk "Klick ausserhalb: cmValid, Fokus unveraendert" "0 2" "$(m M_AUSSEN)"

# Kommando der Schaltflaeche: zweite Zahl ist cmOK als Vergleichswert
got=$(m M_BUTTON); a=${got%% *}; b=${got##* }
if [ -n "$got" ] && [ "$a" = "$b" ]; then pr ok "Klick auf die Schaltflaeche liefert cmOK ($a)"
else pr no "Klick auf die Schaltflaeche: '$got' (erste Zahl muesste cmOK sein)"; fi

# Tab: Rueckgabe != cmValid und der Fokus steht auf der Schaltflaeche (1)
got=$(m TAB)
case "$got" in
  "0 "*) pr no "Tab meldet cmValid (nicht behandelt): '$got'" ;;
  *" 1") pr ok "Tab wechselt den Fokus in der Gruppe ($got)" ;;
  *)     pr no "Tab: '$got' -- Fokus steht nicht auf der Schaltflaeche" ;;
esac

got=$(m ENTER); a=${got%% *}; b=${got##* }
if [ -n "$got" ] && [ "$a" = "$b" ]; then pr ok "Enter auf der Schaltflaeche liefert cmOK ($a)"
else pr no "Enter auf der Schaltflaeche: '$got'"; fi

# Der virtuelle Haken fuers Zeichnen: GroupDraw rief die leere Fassung aus
# TView, eine Liste in einer Gruppe wurde also nie gezeichnet. Messbar daran,
# dass die Eintraege im Gruppenbild auftauchen.
for w in eins zwei drei; do
  if grep -q "$w" "$T/raw.txt"; then pr ok "GroupDraw zeichnet den Listeneintrag '$w'"
  else pr no "Listeneintrag '$w' fehlt im Gruppenbild -- Draw-Override greift nicht"; fi
done

# Zweite Sonde: dieselbe Frage ueber die SCHLEIFE statt ueber die neue
# Verteilstelle. GroupExecute gibt es in beiden Staenden, dieser Teil
# uebersetzt also auch gegen den Vorgaengerstand und scheitert dort am WERT --
# nicht an einem fehlenden Symbol. Das ist der tragfaehige Nachweis.
cat > "$T/sonde2.lyx" <<'LYX'
import std.lyxvision.group;
import std.lyxvision.listview;
import std.lyxvision.view;
import std.lyxvision.types;
import std.lyxvision.consts;
import std.lyxvision.drivers;

fn main(): int64 {
  var g: TGroup := GroupNew(1, 1, 40, 10);
  var lv: TListView := ListViewNew(1, 1, 12, 6, 0);
  lv := ListViewAddItem(lv, "eins");
  lv := ListViewAddItem(lv, "zwei");
  lv := ListViewAddItem(lv, "drei");
  GroupInsert(g, lv);
  GroupSetCurrent(g, lv);
  GroupExecute(g);
  Print("SCHLEIFE_FOKUS ", ListViewGetFocused(lv), "\n");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/sonde2.lyx" -o "$T/sonde2" > "$T/b2.log" 2>&1 && [ -x "$T/sonde2" ]; then
  # Zwei Mal Pfeil nach unten, dann ESC. Der Fokus muss danach auf 2 stehen.
  out=$( printf '\033[B\033[B\033' | ( ulimit -v 2000000; timeout 10 "$T/sonde2" ) 2>/dev/null \
         | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' | grep -oE 'SCHLEIFE_FOKUS [0-9]+' | tail -1 | sed 's/.* //' )
  if [ "$out" = 2 ]; then
    pr ok "GroupExecute: zwei Pfeiltasten aus der Pipe bewegen den Fokus auf 2"
  else
    pr no "GroupExecute: erwartet Fokus 2, gemessen '$out'"
  fi
  # Gegenprobe: zwei Buchstaben duerfen den Fokus NICHT bewegen.
  out=$( printf 'ab\033' | ( ulimit -v 2000000; timeout 10 "$T/sonde2" ) 2>/dev/null \
         | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' | grep -oE 'SCHLEIFE_FOKUS [0-9]+' | tail -1 | sed 's/.* //' )
  if [ "$out" = 0 ]; then
    pr ok "GroupExecute: Buchstaben bewegen den Fokus nicht"
  else
    pr no "GroupExecute: Buchstaben bewegten den Fokus auf '$out'"
  fi
else
  pr no "Sonde 2 uebersetzt nicht: $(grep -iE 'error' "$T/b2.log" | head -1)"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Tasten und Klicks erreichen den fokussierten View, Unbehandeltes bleibt unbehandelt (#2716)"
