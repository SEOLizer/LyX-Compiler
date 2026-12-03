#!/bin/bash
# #2758  TWindow erbte das leere TView.Draw: die Zeichenroutine lag nur als
#        freie Funktion WindowDraw daneben. Ein Fenster in einer Gruppe war
#        damit im Baum und auf dem Bild NICHT da -- GroupDraw rief Draw() und
#        dieser Aufruf tat nichts, ohne Meldung.
#
# #2759  AppDraw fuellte die Desktopflaeche mit einem eigenen FillRect und
#        zeichnete die Kinder des Desktops nie. Ein ueber AppInsertWindow
#        eingehaengtes Fenster war nach jedem AppDraw weg -- und AppRun
#        beginnt mit AppDraw, der erste Bildschirm blieb also leer.
#
# Gemessen wird die WIRKUNG am ausgegebenen Bild (Rahmen und Titel stehen
# darin), nicht das Vorhandensein einer Methode. Dazu beide Seiten: ein
# verstecktes Fenster (ViewHide) darf NICHT erscheinen, sonst waere die
# Pruefung auch von einem Draw erfuellt, das jedes Kind bedingungslos malt.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# ── #2758: GroupDraw zeichnet ein Fenster
cat > "$T/gruppe.lyx" <<'LYX'
import std.lyxvision.group;
import std.lyxvision.window;
import std.lyxvision.view;
import std.lyxvision.drivers;
import std.lyxvision.consts;
import std.lyxvision.types;

fn main(): int64 {
  SetScreenSize(80, 24);
  ScreenInit(80, 24);
  var g: TGroup := GroupNew(1, 1, 80, 24);
  var sichtbar: TWindow := WindowNew(3, 2, 30, 6, "SICHTBAR");
  var versteckt: TWindow := WindowNew(40, 2, 30, 6, "VERSTECKT");
  ViewHide(versteckt);
  GroupInsert(g, sichtbar);
  GroupInsert(g, versteckt);
  GroupDraw(g);
  ScreenFlush();
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/gruppe.lyx" -o "$T/gruppe" > "$T/gruppe.log" 2>&1 && [ -x "$T/gruppe" ]; then
  ( ulimit -v 2000000; timeout 10 "$T/gruppe" ) 2>/dev/null \
    | sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' | tr -d '\r' > "$T/gruppe.out"
  if grep -q 'SICHTBAR' "$T/gruppe.out"; then
    pr ok "#2758 GroupDraw zeichnet den Titel des Fensters"
  else
    pr no "#2758 Titel fehlt -- TWindow.Draw zeichnet nichts"
  fi
  # Der Rahmen, nicht nur der Titel: ein Draw, das nur WriteStr des Titels
  # macht, waere von der Pruefung oben erfuellt.
  if grep -q '─' "$T/gruppe.out" && grep -q '│' "$T/gruppe.out"; then
    pr ok "#2758 der Rahmen steht auf der Flaeche"
  else
    pr no "#2758 keine Rahmenzeichen im Bild"
  fi
  # Gegenprobe: das versteckte Fenster darf nicht erscheinen.
  if grep -q 'VERSTECKT' "$T/gruppe.out"; then
    pr no "#2758 ein verstecktes Fenster wurde gezeichnet (sfVisible ignoriert)"
  else
    pr ok "#2758 ein verstecktes Fenster bleibt weg"
  fi
else
  pr no "Sonde #2758 uebersetzt nicht: $(grep -iE 'error' "$T/gruppe.log" | head -1)"
fi

# ── #2759: AppDraw zeichnet die Fenster des Desktops
cat > "$T/app.lyx" <<'LYX'
import std.lyxvision.tapplication;
import std.lyxvision.window;
import std.lyxvision.group;
import std.lyxvision.view;
import std.lyxvision.drivers;
import std.lyxvision.consts;
import std.lyxvision.types;

fn main(): int64 {
  var a: TApplication := new TApplication();
  AppInit(a);
  ScreenInit(GetScreenWidth(), GetScreenHeight());
  var w: TWindow := WindowNew(5, 5, 30, 8, "DESKFENSTER");
  var h: TWindow := WindowNew(40, 5, 30, 8, "UNSICHTBAR");
  ViewHide(h);
  GroupInsert(a.deskTop, w);
  GroupInsert(a.deskTop, h);
  // Der entscheidende Aufruf: AppDraw allein muss das Fenster zeigen. Vorher
  // fuellte es die Flaeche und ueberdeckte damit jedes vorher gezeichnete
  // Fenster.
  AppDraw(a);
  ScreenFlush();
  AppDone(a);
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/app.lyx" -o "$T/app" > "$T/app.log" 2>&1 && [ -x "$T/app" ]; then
  # AppDone raeumt das Bild auf (ClearScreen); gemessen wird der Abschnitt VOR
  # dem letzten Loeschen.
  ( ulimit -v 2000000; timeout 10 "$T/app" < /dev/null ) 2>/dev/null > "$T/app.raw"
  python3 - "$T/app.raw" "$T/app.seg" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
teile = d.split(b'\x1b[2J')
open(sys.argv[2], 'wb').write(teile[-2] if len(teile) > 1 else d)
PY
  sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' "$T/app.seg" | tr -d '\r' > "$T/app.out"
  if grep -q 'DESKFENSTER' "$T/app.out"; then
    pr ok "#2759 AppDraw zeichnet das Fenster am Desktop"
  else
    pr no "#2759 Fenster fehlt nach AppDraw -- der Desktop zeichnet seine Kinder nicht"
  fi
  # Beide Seiten: ein verstecktes Fenster am Desktop darf nicht erscheinen --
  # sonst waere die Pruefung oben auch von einem Zeichnen erfuellt, das jedes
  # Kind bedingungslos malt.
  if grep -q 'UNSICHTBAR' "$T/app.out"; then
    pr no "#2759 ein verstecktes Fenster am Desktop wurde gezeichnet"
  else
    pr ok "#2759 ein verstecktes Fenster am Desktop bleibt weg"
  fi
else
  pr no "Sonde #2759 uebersetzt nicht: $(grep -iE 'error' "$T/app.log" | head -1)"
fi

# ── Das Beispiel selbst: es muss uebersetzen und ohne Eingabe enden
if "$LYXC" --std-path="$REPO" examples/lyxvision/lyxvision_hwinfo.lyx \
     -o "$T/hwinfo" > "$T/hwinfo.log" 2>&1 && [ -x "$T/hwinfo" ]; then
  pr ok "Beispiel lyxvision_hwinfo.lyx uebersetzt"
  ( ulimit -v 2000000; timeout 20 "$T/hwinfo" < /dev/null ) > "$T/hwinfo.raw" 2>&1
  rc=$?
  if [ "$rc" = 0 ]; then
    pr ok "Beispiel endet bei erschoepfter Eingabe (rc 0)"
  else
    pr no "Beispiel endet mit rc $rc"
  fi
  python3 - "$T/hwinfo.raw" "$T/hwinfo.seg" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
teile = d.split(b'\x1b[2J')
open(sys.argv[2], 'wb').write(teile[-2] if len(teile) > 1 else d)
PY
  sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' "$T/hwinfo.seg" | tr -d '\r' > "$T/hwinfo.out"
  for wort in Datei Hilfe Prozessor Befehlssaetze Hersteller Cacheebenen; do
    if grep -q "$wort" "$T/hwinfo.out"; then
      pr ok "Beispiel zeigt '$wort'"
    else
      pr no "Beispiel zeigt '$wort' nicht"
    fi
  done
  # Menue oeffnen und 'Beenden' waehlen: danach darf die Anwendung auf weitere
  # Tasten NICHT mehr zeichnen. Gemessen an der Ausgabemenge -- zwanzig F5
  # nach dem Abbruch kosten nichts, vor dem Abbruch je ein ganzes Bild.
  printf '\033[21~\033[B\033[B\r' > "$T/ende.keys"
  i=0; while [ $i -lt 20 ]; do printf '\033[19~' >> "$T/ende.keys"; i=$((i+1)); done
  # Dieselbe Folge ohne die Auswahl: nur das Menue oeffnen. Die Anwendung
  # laeuft weiter, die zwanzig F5 zeichnen zwanzig Bilder.
  # #2762: hier stand 'F10, Ab, Enter' -- also Enter auf dem TRENNER, der
  # damals ein waehlbarer Eintrag war und 0 zurueckgab. Seit der Trenner
  # uebersprungen wird, trifft dieselbe Folge 'Beenden'.
  printf '\033[21~' > "$T/weiter.keys"
  i=0; while [ $i -lt 20 ]; do printf '\033[19~' >> "$T/weiter.keys"; i=$((i+1)); done
  ( ulimit -v 2000000; timeout 20 "$T/hwinfo" < "$T/ende.keys" ) > "$T/ende.raw" 2>&1
  ( ulimit -v 2000000; timeout 20 "$T/hwinfo" < "$T/weiter.keys" ) > "$T/weiter.raw" 2>&1
  be=$(wc -c < "$T/ende.raw"); bw=$(wc -c < "$T/weiter.raw")
  if [ "$be" -lt "$bw" ]; then
    pr ok "Datei->Beenden beendet die Anwendung ($be Byte gegen $bw weiterlaufend)"
  else
    pr no "Datei->Beenden beendet nicht: $be Byte gegen $bw"
  fi
  # Gegenprobe zur Zahl: der weiterlaufende Lauf muss die Bilder wirklich
  # gezeichnet haben, sonst vergleicht die Pruefung zwei Fehlschlaege.
  if [ "$bw" -gt 50000 ]; then
    pr ok "der weiterlaufende Lauf zeichnet die zwanzig Bilder ($bw Byte)"
  else
    pr no "der weiterlaufende Lauf zeichnet zu wenig ($bw Byte) -- F5 wirkt nicht"
  fi
else
  pr no "Beispiel uebersetzt nicht: $(grep -iE 'error' "$T/hwinfo.log" | head -1)"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: TWindow zeichnet sich selbst, der Desktop zeichnet seine Fenster, Beispiel laeuft (#2758, #2759)"
