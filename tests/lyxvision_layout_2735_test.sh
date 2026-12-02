#!/bin/bash
# #2735: Die Bibliothek hatte keinen Layoutbegriff. growMode verschiebt Kanten
# proportional mit -- "Menueleiste oben, Statuszeile unten, Rest in zwei
# Spalten im Verhaeltnis 1:2" liess sich damit nicht ausdruecken, und jede
# solche Angabe musste als Rechnung an der Aufrufstelle stehen. Genau solche
# Rechnungen waren die Defekte #2717 (sizeX / 2 - 10) und #2733 (80x24 an
# sieben Stellen).
#
# Umgesetzt ist Form A: geschachtelte Teilung mit fest, Anteil und Rest, dazu
# Ausrichtung je Bereich.
#
# Die tragende Invariante ist, dass die Bereiche die Flaeche LUECKENLOS und
# OHNE UEBERLAPPUNG ausfuellen. Sie allein genuegt aber nicht -- sie waere
# auch von einer falschen Reihenfolge erfuellt. Darum zusaetzlich die Lage
# jedes Bereichs einzeln, und die Rundung an einer Flaeche, die nicht glatt
# aufgeht.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/l.lyx" <<'LYX'
import std.lyxvision.layout;
import std.lyxvision.view;
import std.lyxvision.types;
import std.lyxvision.consts;

fn zeig(name: pchar, l: TLayout, i: int64) {
  var r: TRect := LayoutRect(l, i);
  Print(name, " ", r.ax, " ", r.ay, " ", r.bx, " ", r.by, "\n");
}

fn main(): int64 {
  // Die Form aus dem Entwurf, auf 80x24
  var l: TLayout := LayoutNew(ltVertikal, 1, 1, 80, 24);
  var mb: int64 := LayoutAddFest(l, 1);
  var mitte: int64 := LayoutAddRest(l);
  var sl: int64 := LayoutAddFest(l, 1);
  Print("RECHNEN ", LayoutRechnen(l), "\n");
  zeig("MENU", l, mb);
  zeig("MITTE", l, mitte);
  zeig("STATUS", l, sl);

  var m: TLayout := LayoutUnter(l, mitte, ltHorizontal);
  var links: int64 := LayoutAddAnteil(m, 1);
  var rechts: int64 := LayoutAddAnteil(m, 2);
  Print("RECHNEN2 ", LayoutRechnen(m), "\n");
  zeig("LINKS", m, links);
  zeig("RECHTS", m, rechts);

  // Rundung: 10 Spalten auf drei gleiche Anteile. Geht nicht glatt auf --
  // der Rest geht an die VORDEREN Bereiche, festgelegt und nicht zufaellig.
  var r3: TLayout := LayoutNew(ltHorizontal, 1, 1, 10, 1);
  var a: int64 := LayoutAddAnteil(r3, 1);
  var b: int64 := LayoutAddAnteil(r3, 1);
  var c: int64 := LayoutAddAnteil(r3, 1);
  LayoutRechnen(r3);
  zeig("D1", r3, a);
  zeig("D2", r3, b);
  zeig("D3", r3, c);

  // Ohne LayoutRechnen gibt es keine geratenen Werte
  var ung: TLayout := LayoutNew(ltVertikal, 1, 1, 10, 10);
  var u1: int64 := LayoutAddRest(ung);
  zeig("UNGERECHNET", ung, u1);

  // Mindestmaß groesser als die Flaeche: muss laut scheitern
  var k: TLayout := LayoutNew(ltVertikal, 1, 1, 10, 3);
  LayoutAddFest(k, 2);
  var k2: int64 := LayoutAddRest(k);
  LayoutSetMindest(k, k2, 50);
  Print("ZUENG ", LayoutRechnen(k), "\n");

  // Leeres Layout: ebenfalls laut
  var leer: TLayout := LayoutNew(ltVertikal, 1, 1, 10, 10);
  Print("LEER ", LayoutRechnen(leer), "\n");

  // Ausrichtung: ein 4 Spalten breiter View in einem 20x5-Bereich
  var au: TLayout := LayoutNew(ltHorizontal, 1, 1, 20, 5);
  var feld: int64 := LayoutAddRest(au);
  LayoutRechnen(au);
  LayoutSetAusrichtung(au, feld, alEnde, alZentriert);
  var v: TView := ViewCreate(1, 1, 4, 1);
  LayoutPlatziere(au, feld, v);
  Print("ENDE ", v.originX, " ", v.originY, " ", v.sizeX, " ", v.sizeY, "\n");

  LayoutSetAusrichtung(au, feld, alAnfang, alAnfang);
  var v2: TView := ViewCreate(1, 1, 4, 1);
  LayoutPlatziere(au, feld, v2);
  Print("ANFANG ", v2.originX, " ", v2.originY, " ", v2.sizeX, " ", v2.sizeY, "\n");

  LayoutSetAusrichtung(au, feld, alFuellend, alFuellend);
  var v3: TView := ViewCreate(1, 1, 4, 1);
  LayoutPlatziere(au, feld, v3);
  Print("FUELLEND ", v3.originX, " ", v3.originY, " ", v3.sizeX, " ", v3.sizeY, "\n");
  return 0;
}
LYX
if ! "$LYXC" --std-path="$REPO" "$T/l.lyx" -o "$T/l" > "$T/l.log" 2>&1 || [ ! -x "$T/l" ]; then
  echo "FAIL Sonde uebersetzt nicht:"; grep -iE 'error' "$T/l.log" | head -3
  echo "--- 0 PASS, 1 FAIL"; exit 1
fi
( ulimit -v 2000000; timeout 10 "$T/l" ) 2>/dev/null | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' > "$T/l.out"
v() { sed -n "s/^$1 //p" "$T/l.out" | tail -1; }
chk() { if [ "$2" = "$3" ]; then pr ok "$1 = $3"; else pr no "$1: erwartet '$2', gemessen '$3'"; fi; }

chk "LayoutRechnen meldet Erfolg" "0" "$(v RECHNEN)"

# Die Lage jedes Bereichs einzeln: ax ay bx by
chk "Menueleiste ist Zeile 1 ueber die ganze Breite" "1 1 80 1"  "$(v MENU)"
chk "Mitte ist 2..23"                                "1 2 80 23" "$(v MITTE)"
chk "Statuszeile ist Zeile 24"                        "1 24 80 24" "$(v STATUS)"

# Die Invariante: lueckenlos und ohne Ueberlappung. Aus den drei Bereichen
# gerechnet -- Menue endet bei 1, Mitte beginnt bei 2 und endet bei 23,
# Statuszeile beginnt bei 24 und endet bei 24 (= Flaechenende).
m_by=$(printf '%s' "$(v MENU)" | cut -d' ' -f4)
mi_ay=$(printf '%s' "$(v MITTE)" | cut -d' ' -f2)
mi_by=$(printf '%s' "$(v MITTE)" | cut -d' ' -f4)
s_ay=$(printf '%s' "$(v STATUS)" | cut -d' ' -f2)
s_by=$(printf '%s' "$(v STATUS)" | cut -d' ' -f4)
if [ "$mi_ay" = "$((m_by + 1))" ] && [ "$s_ay" = "$((mi_by + 1))" ] && [ "$s_by" = "24" ]; then
  pr ok "die Bereiche kacheln die Flaeche lueckenlos und ohne Ueberlappung"
else
  pr no "Kachelung: Menue endet $m_by, Mitte $mi_ay..$mi_by, Status $s_ay..$s_by (Flaeche endet 24)"
fi

# Geschachtelt 1:2 auf 80 Spalten. 80/3 = 26 Rest 2 -> der vordere Anteil
# bekommt die erste uebrige Spalte: 27 und 53.
chk "geschachtelte Teilung rechnet"  "0" "$(v RECHNEN2)"
chk "linke Spalte 1..27 (Anteil 1)"  "1 2 27 23"  "$(v LINKS)"
chk "rechte Spalte 28..80 (Anteil 2)" "28 2 80 23" "$(v RECHTS)"
li=$(printf '%s' "$(v LINKS)" | cut -d' ' -f3)
re_ax=$(printf '%s' "$(v RECHTS)" | cut -d' ' -f1)
re_bx=$(printf '%s' "$(v RECHTS)" | cut -d' ' -f3)
if [ "$re_ax" = "$((li + 1))" ] && [ "$re_bx" = "80" ]; then
  pr ok "auch geschachtelt bleibt die Teilung lueckenlos bis zum Rand"
else
  pr no "geschachtelt: links endet $li, rechts $re_ax..$re_bx (Rand 80)"
fi

# Rundung bei 10 auf drei Anteile: 4, 3, 3 -- und die Summe ist genau 10.
chk "Rundung: erster Anteil 1..4" "1 1 4 1"  "$(v D1)"
chk "Rundung: zweiter 5..7"       "5 1 7 1"  "$(v D2)"
chk "Rundung: dritter 8..10"      "8 1 10 1" "$(v D3)"

# Beide Seiten: ohne LayoutRechnen gibt es keine geratenen Werte.
chk "ohne LayoutRechnen ein leeres Rechteck" "0 0 0 0" "$(v UNGERECHNET)"

# Scheitern ist laut. Ein stiller Default, der Bereiche auf 0 schrumpft, waere
# genau die unsichtbare Fehlfunktion, die diese Reihe durchzieht.
chk "Mindestmaß groesser als die Flaeche: -2" "-2" "$(v ZUENG)"
chk "Layout ohne Bereiche: -1"                 "-1" "$(v LEER)"

# Ausrichtung. Bereich 20x5, View 4x1.
chk "alEnde/alZentriert setzt auf Spalte 17, Zeile 3" "17 3 4 1" "$(v ENDE)"
chk "alAnfang setzt auf 1/1"                          "1 1 4 1"  "$(v ANFANG)"
chk "alFuellend nimmt den Bereich ganz ein"           "1 1 20 5" "$(v FUELLEND)"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Bereiche mit fest, Anteil und Rest kacheln die Flaeche; Ausrichtung und lautes Scheitern (#2735)"
