#!/bin/bash
# #2754  TApplication rechnete seine drei Bereiche an FUENF Stellen selbst --
#        InitMenuBar, TStatusLine.Init, TDesktop.Init und zwei FillRect in
#        AppDraw. Wer die Menueleiste zweizeilig machen wollte, musste alle
#        fuenf mitziehen; wer eine vergass, bekam eine Luecke oder eine
#        Ueberlappung ohne Meldung. Dazu nannte TDesktop.sizeY die GANZE Hoehe,
#        obwohl zwei Zeilen belegt sind -- ein Klick in die Statuszeile lag
#        nach ViewContains INNERHALB des Desktops.
#
# #2755  TLayout kannte keine Abstaende: Bereiche stiessen aneinander, und ein
#        Rand war nicht verlangbar, ohne die Bereiche selbst kleiner zu
#        rechnen -- also genau die Rechnung an der Aufrufstelle, die das
#        Layout abschaffen soll.
#
# #2756  LY_BY lag auf Offset 64 bei einer Satzgroesse von 64 -- also auf dem
#        ERSTEN Feld des naechsten Satzes. Jeder Schreibzugriff fuer Bereich i
#        ueberschrieb die Art von Bereich i+1. Der erste Durchlauf stimmte
#        zufaellig, der ZWEITE nicht -- und den macht der Resize-Pfad.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# ── #2756: zweimal rechnen muss dasselbe ergeben
cat > "$T/zwei.lyx" <<'LYX'
import std.lyxvision.layout;
import std.lyxvision.types;
import std.lyxvision.consts;
fn zeig(n: pchar, l: TLayout, i: int64) {
  var r: TRect := LayoutRect(l, i);
  Print(n, " ", r.ax, " ", r.ay, " ", r.bx, " ", r.by, "\n");
}
fn main(): int64 {
  var l: TLayout := LayoutNew(ltVertikal, 1, 1, 80, 24);
  var a: int64 := LayoutAddFest(l, 1);
  var b: int64 := LayoutAddRest(l);
  var c: int64 := LayoutAddFest(l, 1);
  LayoutRechnen(l);
  zeig("E1", l, a); zeig("E2", l, b); zeig("E3", l, c);
  LayoutRechnen(l);
  zeig("Z1", l, a); zeig("Z2", l, b); zeig("Z3", l, c);
  // Genau LY_START_CAP Bereiche: beim letzten lag der Schreibzugriff hinter
  // der angeforderten Flaeche.
  var v: TLayout := LayoutNew(ltVertikal, 1, 1, 10, 16);
  var i: int64 := 0;
  while (i < 8) { LayoutAddAnteil(v, 1); i += 1; }
  Print("ACHT ", LayoutRechnen(v), "\n");
  LayoutRechnen(v);
  zeig("ACHT_0", v, 0); zeig("ACHT_7", v, 7);
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/zwei.lyx" -o "$T/zwei" > "$T/zwei.log" 2>&1 && [ -x "$T/zwei" ]; then
  ( ulimit -v 2000000; timeout 10 "$T/zwei" ) 2>/dev/null | sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' > "$T/zwei.out"
  v() { sed -n "s/^$1 //p" "$T/zwei.out" | tail -1; }
  # Der entscheidende Vergleich: erster und zweiter Lauf muessen gleich sein.
  gleich=1
  for n in 1 2 3; do
    [ "$(v E$n)" = "$(v Z$n)" ] || gleich=0
  done
  if [ "$gleich" = 1 ]; then
    pr ok "#2756: zweimal LayoutRechnen ergibt dieselben Grenzen"
  else
    pr no "#2756: zweiter Aufruf weicht ab -- E2='$(v E2)' Z2='$(v Z2)'"
  fi
  # Und die Werte selbst, damit "gleich falsch" nicht als Erfolg gilt.
  if [ "$(v Z2)" = "1 2 80 23" ] && [ "$(v Z3)" = "1 24 80 24" ]; then
    pr ok "#2756: die Grenzen sind nach dem zweiten Aufruf richtig"
  else
    pr no "#2756: nach dem zweiten Aufruf Z2='$(v Z2)' Z3='$(v Z3)'"
  fi
  if [ "$(v ACHT)" = "0" ] && [ "$(v ACHT_0)" = "1 1 10 2" ] && [ "$(v ACHT_7)" = "1 15 10 16" ]; then
    pr ok "#2756: acht Bereiche (= LY_START_CAP) rechnen zweimal richtig"
  else
    pr no "#2756: acht Bereiche -- r='$(v ACHT)' erster='$(v ACHT_0)' letzter='$(v ACHT_7)'"
  fi
else
  pr no "Sonde #2756 uebersetzt nicht: $(grep -iE 'error' "$T/zwei.log" | head -1)"
fi

# ── #2755: Rand und Zwischenraum
cat > "$T/abst.lyx" <<'LYX'
import std.lyxvision.layout;
import std.lyxvision.types;
import std.lyxvision.consts;
fn zeig(n: pchar, l: TLayout, i: int64) {
  var r: TRect := LayoutRect(l, i);
  Print(n, " ", r.ax, " ", r.ay, " ", r.bx, " ", r.by, "\n");
}
fn main(): int64 {
  var a: TLayout := LayoutNew(ltHorizontal, 1, 1, 20, 5);
  LayoutAddAnteil(a, 1); LayoutAddAnteil(a, 1);
  LayoutSetZwischenraum(a, 2);
  Print("ZR ", LayoutRechnen(a), "\n");
  zeig("ZR_0", a, 0); zeig("ZR_1", a, 1);

  var b: TLayout := LayoutNew(ltHorizontal, 1, 1, 20, 5);
  LayoutAddRest(b);
  LayoutSetRand(b, 1);
  Print("RD ", LayoutRechnen(b), "\n");
  zeig("RD_0", b, 0);

  var d: TLayout := LayoutNew(ltHorizontal, 1, 1, 10, 1);
  LayoutAddAnteil(d, 1); LayoutAddAnteil(d, 1); LayoutAddAnteil(d, 1);
  LayoutSetZwischenraum(d, 1);
  LayoutRechnen(d);
  zeig("RU_0", d, 0); zeig("RU_1", d, 1); zeig("RU_2", d, 2);

  var e: TLayout := LayoutNew(ltHorizontal, 1, 1, 4, 1);
  LayoutAddAnteil(e, 1); LayoutAddAnteil(e, 1); LayoutAddAnteil(e, 1);
  LayoutSetZwischenraum(e, 5);
  Print("ENG ", LayoutRechnen(e), "\n");

  var f: TLayout := LayoutNew(ltHorizontal, 1, 1, 4, 4);
  LayoutAddRest(f);
  LayoutSetRand(f, 3);
  Print("RANDENG ", LayoutRechnen(f), "\n");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/abst.lyx" -o "$T/abst" > "$T/abst.log" 2>&1 && [ -x "$T/abst" ]; then
  ( ulimit -v 2000000; timeout 10 "$T/abst" ) 2>/dev/null | sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' > "$T/abst.out"
  w() { sed -n "s/^$1 //p" "$T/abst.out" | tail -1; }
  c() { if [ "$2" = "$3" ]; then pr ok "$1 = $3"; else pr no "$1: erwartet '$2', gemessen '$3'"; fi; }

  c "#2755 Zwischenraum 2, erster Bereich"  "1 1 9 5"   "$(w ZR_0)"
  c "#2755 Zwischenraum 2, zweiter Bereich" "12 1 20 5" "$(w ZR_1)"
  # Die Luecke selbst messen, nicht nur die Grenzen: zwischen 9 und 12 liegen
  # genau zwei Spalten.
  e1=$(printf '%s' "$(w ZR_0)" | cut -d' ' -f3)
  a2=$(printf '%s' "$(w ZR_1)" | cut -d' ' -f1)
  if [ "$((a2 - e1 - 1))" = "2" ]; then
    pr ok "#2755 die Luecke ist genau zwei Spalten breit"
  else
    pr no "#2755 Luecke: $((a2 - e1 - 1)) Spalten statt 2"
  fi
  c "#2755 Rand 1 auf 20x5"                 "2 2 19 4"  "$(w RD_0)"
  # Rundung MIT Zwischenraum: 10 Spalten, zwei Luecken -> 8 verteilbar auf
  # drei Anteile, Rest nach vorn: 3, 3, 2.
  c "#2755 Rundung erster"  "1 1 3 1"  "$(w RU_0)"
  c "#2755 Rundung zweiter" "5 1 7 1"  "$(w RU_1)"
  c "#2755 Rundung dritter" "9 1 10 1" "$(w RU_2)"
  # Beide Seiten: passt es nicht, scheitert es laut statt still auf 0 zu fallen.
  c "#2755 Zwischenraum passt nicht: -2" "-2" "$(w ENG)"
  c "#2755 Rand frisst die Flaeche: -2"  "-2" "$(w RANDENG)"
else
  pr no "Sonde #2755 uebersetzt nicht: $(grep -iE 'error' "$T/abst.log" | head -1)"
fi

# ── #2754: TApplication holt die Grenzen aus dem Layout
cat > "$T/app.lyx" <<'LYX'
import std.lyxvision.tapplication;
import std.lyxvision.layout;
import std.lyxvision.view;
import std.lyxvision.drivers;
import std.lyxvision.types;
import std.lyxvision.consts;

fn main(): int64 {
  var a: TApplication := new TApplication();
  // AppInit ruft InitDriver, das die Groesse selbst erfragt -- in einer Pipe
  // sind das STD_BREITE x STD_HOEHE (80x24).
  AppInit(a);
  var h: int64 := GetScreenHeight();
  var w: int64 := GetScreenWidth();
  Print("FLAECHE ", w, " ", h, "\r\n");
  Print("MENU ", a.menuBar.originY, " ", a.menuBar.sizeX, " ", a.menuBar.sizeY, "\r\n");
  Print("DESK ", a.deskTop.originY, " ", a.deskTop.sizeX, " ", a.deskTop.sizeY, "\r\n");
  Print("STAT ", a.statusLine.originY, " ", a.statusLine.sizeX, " ", a.statusLine.sizeY, "\r\n");
  var d1: int64 := 0;
  if (ViewContains(a.deskTop, 1, h)) { d1 := 1; }
  Print("STATUSKLICK ", d1, "\r\n");
  var d2: int64 := 0;
  if (ViewContains(a.deskTop, 1, 2)) { d2 := 1; }
  Print("DESKKLICK ", d2, "\r\n");
  SetScreenSize(60, 20);
  AppRelayout(a);
  Print("R_MENU ", a.menuBar.originY, " ", a.menuBar.sizeX, "\r\n");
  Print("R_DESK ", a.deskTop.originY, " ", a.deskTop.sizeY, "\r\n");
  Print("R_STAT ", a.statusLine.originY, " ", a.statusLine.sizeX, "\r\n");
  AppDone(a);
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/app.lyx" -o "$T/app" > "$T/app.log" 2>&1 && [ -x "$T/app" ]; then
  ( ulimit -v 2000000; timeout 10 "$T/app" ) 2>/dev/null \
    | sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' | tr -d '\r' > "$T/app.out"
  # Am ZEILENANFANG lesen: "MENU …" kommt auch in "R_MENU …" vor, ein
  # ungebundenes Muster traf mit tail -1 die Relayout-Zeile.
  gg() { sed -n "s/^$1 //p" "$T/app.out" | tail -1; }

  fl=$(gg FLAECHE); hh=$(printf '%s' "$fl" | cut -d' ' -f2); ww=$(printf '%s' "$fl" | cut -d' ' -f1)
  if [ -n "$hh" ]; then
    pr ok "#2754 Anwendung laeuft auf ${ww}x${hh}"
  else
    pr no "#2754 Flaeche nicht ablesbar"
  fi
  # Menueleiste Zeile 1, eine Zeile hoch, ganze Breite
  if [ "$(gg MENU)" = "1 $ww 1" ]; then
    pr ok "#2754 Menueleiste: Zeile 1, Breite $ww, eine Zeile"
  else
    pr no "#2754 Menueleiste: '$(gg MENU)', erwartet '1 $ww 1'"
  fi
  # Desktop ab Zeile 2, Hoehe h-2 -- NICHT die ganze Hoehe
  if [ "$(gg DESK)" = "2 $ww $((hh - 2))" ]; then
    pr ok "#2754 Desktop: ab Zeile 2, Hoehe $((hh - 2)) (nicht $hh)"
  else
    pr no "#2754 Desktop: '$(gg DESK)', erwartet '2 $ww $((hh - 2))'"
  fi
  if [ "$(gg STAT)" = "$hh $ww 1" ]; then
    pr ok "#2754 Statuszeile: Zeile $hh, Breite $ww, eine Zeile"
  else
    pr no "#2754 Statuszeile: '$(gg STAT)', erwartet '$hh $ww 1'"
  fi
  # Der Kern des Befunds: ein Klick in die Statuszeile ist KEIN Desktop-Treffer.
  if [ "$(gg STATUSKLICK)" = "0" ]; then
    pr ok "#2754 ein Klick in die Statuszeile liegt nicht im Desktop"
  else
    pr no "#2754 Klick in die Statuszeile gilt als Desktop-Treffer -- sizeY ist zu gross"
  fi
  # Gegenprobe: ein Klick IM Desktop muss treffen, sonst waere die Pruefung
  # von einem Desktop der Groesse 0 erfuellt.
  if [ "$(gg DESKKLICK)" = "1" ]; then
    pr ok "#2754 ein Klick im Desktop trifft"
  else
    pr no "#2754 Klick im Desktop trifft nicht -- Desktop zu klein"
  fi
  # Nach einer Groessenaenderung wandern alle drei mit.
  if [ "$(gg R_MENU)" = "1 60" ] && [ "$(gg R_DESK)" = "2 18" ] && [ "$(gg R_STAT)" = "20 60" ]; then
    pr ok "#2754 nach AppRelayout auf 60x20 wandern alle drei Bereiche mit"
  else
    pr no "#2754 nach Relayout: MENU='$(gg R_MENU)' DESK='$(gg R_DESK)' STAT='$(gg R_STAT)'"
  fi
else
  pr no "Sonde #2754 uebersetzt nicht: $(grep -iE 'error' "$T/app.log" | head -1)"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: TApplication teilt ueber TLayout, Abstaende wirken, zweimal Rechnen ist stabil (#2754, #2755, #2756)"
