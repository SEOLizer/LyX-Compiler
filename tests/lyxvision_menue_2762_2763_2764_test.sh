#!/bin/bash
# #2762  MenuAddSeparator legte einen GEWOEHNLICHEN Eintrag mit dem Namen "-"
#        an. Ein Trenner war damit kein eigener Eintragstyp: die Auswahl blieb
#        auf ihm stehen (ein Tastendruck zu viel, Hervorhebung auf etwas, das
#        kein Kommando tragen kann), und gezeichnet wurde ein einzelner Strich
#        am linken Rand statt einer Linie ueber die Dropdownbreite.
#
# #2763  AppRun prueft kbEsc VOR der Verteilung. Bei offenem Dropdown beendete
#        ESC die ganze Anwendung -- MenuBarHandleKey hat den richtigen Zweig
#        (MenuBarCloseMenu), er wurde nur nie erreicht. Ctrl-C muss weiter in
#        JEDER Lage abbrechen (#2738), das ist nicht derselbe Zweig.
#
# #2764  MenuBarDraw setzte die Titel in festen Abstaenden von 8 Spalten: ein
#        Titel ueber 7 Zeichen wurde vom naechsten ueberschrieben, und das
#        Dropdown ging immer an mb.originX auf, 20 Spalten breit, unabhaengig
#        vom aktiven Titel und vom laengsten Eintrag. Derselbe Fehler stand in
#        AppDrawMenuBar und wurde dort mit #2718 beseitigt (mit 10 statt 8).
#
# Gemessen wird die WIRKUNG, nicht das Vorhandensein: die Spaltenlage im
# ausgegebenen Bild, der Index der Auswahl nach einem Schritt, und bei #2763
# zwei Laeufe mit identischer Tastenfolge bis auf EINE Taste.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# Zerlegt das geflushte Bild (eine Folge von 80*24 Zeichen) in Zeilen und gibt
# die verlangte Zeile aus -- die Spaltenlage ist der Messwert, nicht ein Wort.
zeile() { # $1 = Datei, $2 = Zeilennummer ab 1
  python3 - "$1" "$2" <<'PY'
import sys
d = open(sys.argv[1], encoding='utf-8', errors='replace').read().splitlines()
bild = d[-1] if d else ''
n = int(sys.argv[2])
print(bild[(n-1)*80:n*80].rstrip())
PY
}

# ── #2762 und #2764: Auswahl, Trennerlinie, Titelspalten, Dropdownlage
cat > "$T/menue.lyx" <<'LYX'
import std.lyxvision.menu;
import std.lyxvision.drivers;
import std.lyxvision.consts;
import std.lyxvision.types;

fn main(): int64 {
  SetScreenSize(80, 24);
  ScreenInit(80, 24);
  var mb: TMenuBar := MenuBarNew(1, 1, 80, 1);

  // Zwei Trenner HINTEREINANDER: eine Fassung, die nur einen ueberspringt,
  // bleibt auf dem zweiten stehen.
  var a: TMenu := MenuNew("Datei");
  MenuAddItem(a, "Aktualisieren", 1000, 0, 0);
  MenuAddSeparator(a);
  MenuAddSeparator(a);
  MenuAddItem(a, "Beenden", 1, 0, 0);
  MenuBarAddMenu(mb, a);

  var b: TMenu := MenuNew("Werkzeugkasten");
  MenuAddItem(b, "Eins", 1001, 0, 0);
  MenuBarAddMenu(mb, b);

  var c: TMenu := MenuNew("ZWEITER");
  MenuAddItem(c, "Zwei", 1002, 0, 0);
  MenuBarAddMenu(mb, c);

  // Ein Menue aus LAUTER Trennern: hier haengt eine Fassung, die "bis zum
  // naechsten waehlbaren" sucht, ohne den Index zu begrenzen.
  var nur: TMenu := MenuNew("Nur");
  MenuAddSeparator(nur);
  MenuAddSeparator(nur);
  MenuBarAddMenu(mb, nur);

  MenuBarOpenMenu(mb, 0);
  Print("OFFEN ", mb.activeItem, "\n");
  MenuBarSelectNext(mb);
  Print("AB ", mb.activeItem, "\n");
  MenuBarSelectPrev(mb);
  Print("AUF ", mb.activeItem, "\n");
  MenuBarSelectNext(mb);
  Print("ENTER ", MenuBarHandleKey(mb, kbEnter), "\n");

  MenuBarOpenMenu(mb, 3);
  Print("NUR_OFFEN ", mb.activeItem, "\n");
  MenuBarSelectNext(mb);
  Print("NUR_AB ", mb.activeItem, "\n");
  Print("NUR_ENTER ", MenuBarHandleKey(mb, kbEnter), "\n");

  // Gezeichnet wird mit offenem Dropdown des ZWEITEN Menues -- seine linke
  // Spalte ist der Messwert fuer #2764.
  MenuBarOpenMenu(mb, 1);
  MenuBarDraw(mb);
  ScreenFlush();
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/menue.lyx" -o "$T/menue" > "$T/menue.log" 2>&1 && [ -x "$T/menue" ]; then
  ( ulimit -v 2000000; timeout 10 "$T/menue" < /dev/null ) 2>/dev/null \
    | sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' | tr -d '\r' > "$T/menue.out"
  v() { sed -n "s/^$1 //p" "$T/menue.out" | tail -1; }

  if [ "$(v OFFEN)" = "0" ]; then
    pr ok "#2762 ein geoeffnetes Menue steht auf dem ersten waehlbaren Eintrag"
  else
    pr no "#2762 nach dem Oeffnen activeItem=$(v OFFEN)"
  fi
  # Der Kern: EIN Schritt nach unten ueberspringt BEIDE Trenner.
  if [ "$(v AB)" = "3" ]; then
    pr ok "#2762 ein Schritt nach unten ueberspringt zwei Trenner (activeItem 0 -> 3)"
  else
    pr no "#2762 ein Schritt nach unten fuehrt auf activeItem=$(v AB), erwartet 3"
  fi
  if [ "$(v AUF)" = "0" ]; then
    pr ok "#2762 ein Schritt nach oben ueberspringt sie ebenso (3 -> 0)"
  else
    pr no "#2762 nach oben activeItem=$(v AUF), erwartet 0"
  fi
  # Beide Seiten: der waehlbare Eintrag muss sein Kommando auch liefern,
  # sonst waere die Pruefung oben von einer Auswahl erfuellt, die nirgends
  # stehen bleibt.
  if [ "$(v ENTER)" = "1" ]; then
    pr ok "#2762 Enter auf 'Beenden' liefert cmQuit (1)"
  else
    pr no "#2762 Enter liefert $(v ENTER), erwartet 1"
  fi
  if [ "$(v NUR_OFFEN)" = "-1" ] && [ "$(v NUR_AB)" = "-1" ] && [ "$(v NUR_ENTER)" = "0" ]; then
    pr ok "#2762 ein Menue aus lauter Trennern waehlt nichts aus und haengt nicht"
  else
    pr no "#2762 Menue aus Trennern: offen=$(v NUR_OFFEN) ab=$(v NUR_AB) enter=$(v NUR_ENTER)"
  fi

  titel=$(zeile "$T/menue.out" 1)
  # #2764: jeder Titel VOLLSTAENDIG, und zwischen zweien mindestens eine
  # Leerspalte. Vorher endete 'Werkzeugkasten' nach 'Werkzeug' und 'ZWEITER'
  # klebte daran.
  if printf '%s' "$titel" | grep -q 'Datei  Werkzeugkasten  ZWEITER  Nur'; then
    pr ok "#2764 alle vier Titel stehen vollstaendig und mit Abstand: '$titel'"
  else
    pr no "#2764 Titelzeile '$titel'"
  fi
  # Die Startspalte des zweiten Titels: 1 (Rand) + 1 + 'Datei' (5) + 2 = 9.
  sp=$(python3 -c 'import sys; print(sys.argv[1].find("Werkzeugkasten") + 1)' "$titel")
  if [ "$sp" = "9" ]; then
    pr ok "#2764 'Werkzeugkasten' beginnt in Spalte 9 (aus den Titellaengen gerechnet)"
  else
    pr no "#2764 'Werkzeugkasten' beginnt in Spalte $sp, erwartet 9"
  fi
  # Das Dropdown gehoert UNTER diesen Titel: linke Spalte 8 (eine Spalte
  # Rahmen links vom Text). Vorher stand es immer auf mb.originX = 1.
  dz=$(zeile "$T/menue.out" 2)
  dsp=$(python3 -c 'import sys; s=sys.argv[1]; print(len(s)-len(s.lstrip())+1)' "$dz")
  if [ "$dsp" = "8" ]; then
    pr ok "#2764 das Dropdown oeffnet unter seinem Titel (Spalte 8)"
  else
    pr no "#2764 das Dropdown beginnt in Spalte $dsp, erwartet 8 -- Zeile '$dz'"
  fi
  # Breite aus dem laengsten Eintrag ('Eins' + 4 = 8, Mindestbreite 12), also
  # nicht mehr die festen 20.
  dbr=$(python3 -c 'import sys; print(len(sys.argv[1].strip()))' "$dz")
  if [ "$dbr" = "12" ]; then
    pr ok "#2764 die Dropdownbreite kommt aus dem Inhalt (12 statt fester 20)"
  else
    pr no "#2764 Dropdownbreite $dbr, erwartet 12"
  fi
else
  pr no "Sonde #2762/#2764 uebersetzt nicht: $(grep -iE 'error' "$T/menue.log" | head -1)"
fi

# ── #2762: die Trennerlinie geht ueber die ganze Dropdownbreite
cat > "$T/linie.lyx" <<'LYX'
import std.lyxvision.menu;
import std.lyxvision.drivers;
import std.lyxvision.consts;
import std.lyxvision.types;

fn main(): int64 {
  SetScreenSize(80, 24);
  ScreenInit(80, 24);
  var mb: TMenuBar := MenuBarNew(1, 1, 80, 1);
  var m: TMenu := MenuNew("Datei");
  MenuAddItem(m, "Aktualisieren", 1000, 0, 0);
  MenuAddSeparator(m);
  MenuAddItem(m, "Beenden", 1, 0, 0);
  MenuBarAddMenu(mb, m);
  MenuBarOpenMenu(mb, 0);
  MenuBarDraw(mb);
  ScreenFlush();
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/linie.lyx" -o "$T/linie" > "$T/linie.log" 2>&1 && [ -x "$T/linie" ]; then
  ( ulimit -v 2000000; timeout 10 "$T/linie" < /dev/null ) 2>/dev/null \
    | sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' | tr -d '\r' > "$T/linie.out"
  # Zeile 2 = obere Rahmenkante, 3 = 'Aktualisieren', 4 = Trenner, 5 = 'Beenden'
  tr_z=$(zeile "$T/linie.out" 4)
  be_z=$(zeile "$T/linie.out" 5)
  # 'Aktualisieren' (13) + 4 = 17 Spalten breit, Trennerlinie also ein linkes
  # T-Stueck, 15 waagerechte Linien und ein rechtes T-Stueck.
  # #2861: Die Zeichen kommen jetzt aus derselben Tabelle wie der Rahmen
  # (RahmenZeichen in std.lyxvision.drivers) -- vorher standen hier '+' und
  # '-' fest, also ASCII im Dropdown neben einem Unicode-Rahmen im selben
  # Bild. Die T-Stuecke sind der Unterschied zu einer Linie, die stumpf an der
  # Rahmenkante endet.
  if printf '%s' "$tr_z" | grep -q '^ *├───────────────┤$'; then
    pr ok "#2762 der Trenner ist eine Linie ueber die ganze Dropdownbreite: '$(printf '%s' "$tr_z" | tr -d ' ')'"
  else
    pr no "#2762 Trennerzeile '$tr_z'"
  fi
  # Gegenprobe: in dieser Zeile darf KEIN einzelner Strich am linken Rand mit
  # Leerraum danach stehen -- genau das Bild vor dem Fix.
  if printf '%s' "$tr_z" | grep -qE '[│|]- *[│|]'; then
    pr no "#2762 der Trenner steht weiter als Text '-' in einer Eintragszeile"
  else
    pr ok "#2762 kein einzelner Strich als Eintragstext"
  fi
  if printf '%s' "$be_z" | grep -q 'Beenden'; then
    pr ok "#2762 der Eintrag nach dem Trenner steht weiter im Bild"
  else
    pr no "#2762 'Beenden' fehlt nach dem Trenner -- Zeile '$be_z'"
  fi
else
  pr no "Sonde Trennerlinie uebersetzt nicht: $(grep -iE 'error' "$T/linie.log" | head -1)"
fi

# ── #2764 Gegenprobe: ein Titel am rechten Rand -- das Dropdown muss nach
#    links rutschen, statt rechts hinauszulaufen.
cat > "$T/rand.lyx" <<'LYX'
import std.lyxvision.menu;
import std.lyxvision.drivers;
import std.lyxvision.consts;
import std.lyxvision.types;

fn main(): int64 {
  SetScreenSize(80, 24);
  ScreenInit(80, 24);
  var mb: TMenuBar := MenuBarNew(60, 1, 21, 1);
  var m: TMenu := MenuNew("Ende");
  MenuAddItem(m, "Sehr langer Eintrag hier", 1003, 0, 0);
  MenuBarAddMenu(mb, m);
  MenuBarOpenMenu(mb, 0);
  MenuBarDraw(mb);
  ScreenFlush();
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/rand.lyx" -o "$T/rand" > "$T/rand.log" 2>&1 && [ -x "$T/rand" ]; then
  ( ulimit -v 2000000; timeout 10 "$T/rand" < /dev/null ) 2>/dev/null \
    | sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' | tr -d '\r' > "$T/rand.out"
  rz=$(zeile "$T/rand.out" 2)
  rsp=$(python3 -c 'import sys; s=sys.argv[1]; print(len(s)-len(s.lstrip())+1)' "$rz")
  rbr=$(python3 -c 'import sys; print(len(sys.argv[1].strip()))' "$rz")
  # 'Sehr langer Eintrag hier' (24) + 4 = 28 Spalten. Unter dem Titel waere
  # die linke Spalte 60, also 60+28-1 = 87 > 80. Erwartet: 80-28+1 = 53.
  if [ "$rbr" = "28" ] && [ "$rsp" = "53" ]; then
    pr ok "#2764 ein Dropdown am rechten Rand rutscht nach links (Spalte 53, Breite 28)"
  else
    pr no "#2764 Dropdown am Rand: Spalte $rsp Breite $rbr, erwartet 53 und 28"
  fi
  # Und der Eintrag steht vollstaendig im Bild, nicht abgeschnitten.
  if grep -q 'Sehr langer Eintrag hier' "$T/rand.out"; then
    pr ok "#2764 der lange Eintrag steht vollstaendig im Bild"
  else
    pr no "#2764 der lange Eintrag ist abgeschnitten"
  fi
else
  pr no "Sonde Rand uebersetzt nicht: $(grep -iE 'error' "$T/rand.log" | head -1)"
fi

# ── #2763: ESC bei offenem Menue schliesst das Menue, ohne Menue beendet es
#    die Anwendung, Ctrl-C beendet in beiden Lagen.
if "$LYXC" --std-path="$REPO" examples/lyxvision/lyxvision_hwinfo.lyx \
     -o "$T/hwinfo" > "$T/hwinfo.log" 2>&1 && [ -x "$T/hwinfo" ]; then
  # Je Lauf dieselbe Folge, nur der zweite Tastendruck unterscheidet sich;
  # danach zwanzigmal F5. Jedes F5 zeichnet ein ganzes Bild, kostet also
  # Ausgabe -- solange die Anwendung laeuft.
  f5() { i=0; while [ $i -lt 20 ]; do printf '\033[19~' >> "$1"; i=$((i+1)); done; }
  printf '\033[21~\033'      > "$T/menue_esc.keys";  f5 "$T/menue_esc.keys"
  printf '\033'              > "$T/blank_esc.keys";  f5 "$T/blank_esc.keys"
  printf '\033[21~\003'      > "$T/menue_ctrlc.keys"; f5 "$T/menue_ctrlc.keys"
  printf '\003'              > "$T/blank_ctrlc.keys"; f5 "$T/blank_ctrlc.keys"
  for n in menue_esc blank_esc menue_ctrlc blank_ctrlc; do
    ( ulimit -v 2000000; timeout 20 "$T/hwinfo" < "$T/$n.keys" ) > "$T/$n.raw" 2>&1
    eval "b_$n=$(wc -c < "$T/$n.raw")"
  done
  # Zuerst die Gegenprobe zur Zahl: ein laufender Lauf muss die zwanzig
  # Bilder wirklich zeichnen, sonst vergleicht die Pruefung zwei Fehlschlaege.
  if [ "$b_menue_esc" -gt 50000 ]; then
    pr ok "#2763 nach F10+ESC laeuft die Anwendung und zeichnet die zwanzig Bilder ($b_menue_esc Byte)"
  else
    pr no "#2763 nach F10+ESC ist die Anwendung weg ($b_menue_esc Byte) -- ESC beendet trotz offenem Menue"
  fi
  if [ "$b_blank_esc" -lt 20000 ] && [ "$b_blank_esc" -lt "$b_menue_esc" ]; then
    pr ok "#2763 ESC ohne offenes Menue beendet die Anwendung ($b_blank_esc Byte gegen $b_menue_esc)"
  else
    pr no "#2763 ESC ohne Menue beendet nicht: $b_blank_esc Byte gegen $b_menue_esc"
  fi
  # #2738 bleibt: Ctrl-C bricht in JEDER Lage ab, auch bei offenem Dropdown.
  if [ "$b_menue_ctrlc" -lt 20000 ]; then
    pr ok "#2763 Ctrl-C beendet auch bei offenem Menue ($b_menue_ctrlc Byte)"
  else
    pr no "#2763 Ctrl-C bei offenem Menue beendet nicht ($b_menue_ctrlc Byte)"
  fi
  if [ "$b_blank_ctrlc" -lt 20000 ]; then
    pr ok "#2763 Ctrl-C ohne offenes Menue beendet ($b_blank_ctrlc Byte)"
  else
    pr no "#2763 Ctrl-C ohne Menue beendet nicht ($b_blank_ctrlc Byte)"
  fi
  # Und das Kommando des Menues wirkt weiter: F10, Ab, Enter waehlt seit
  # #2762 'Beenden' (der Trenner wird uebersprungen).
  printf '\033[21~\033[B\r' > "$T/ende.keys"; f5 "$T/ende.keys"
  ( ulimit -v 2000000; timeout 20 "$T/hwinfo" < "$T/ende.keys" ) > "$T/ende.raw" 2>&1
  be=$(wc -c < "$T/ende.raw")
  if [ "$be" -lt 20000 ]; then
    pr ok "#2762 F10, Ab, Enter trifft 'Beenden' -- ein Schritt weniger als vorher ($be Byte)"
  else
    pr no "#2762 F10, Ab, Enter beendet nicht ($be Byte) -- der Trenner wird noch angewaehlt"
  fi
else
  pr no "Beispiel uebersetzt nicht: $(grep -iE 'error' "$T/hwinfo.log" | head -1)"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Trenner sind keine Eintraege, ESC schliesst das Menue, Titel und Dropdown rechnen mit ihren Breiten (#2762, #2763, #2764)"
