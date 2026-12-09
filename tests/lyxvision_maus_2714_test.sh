#!/bin/bash
# #2714: EnableMouse schaltete die SGR-Mausmeldung ein, aber nichts wertete sie
# aus. Ein einzelner Klick erzeugte zehn Pseudo-Tastenereignisse, das erste
# davon cmQuit -- jede Mausbewegung beendete die Anwendung.
#
# Gemessen werden die WERTE in TEvent, nicht ob ueberhaupt etwas ankommt: dass
# etwas ankam, war ja gerade der Defekt. Beide Seiten: die richtigen Meldungen
# muessen die richtigen Werte ergeben UND eine Tastenfolge darf kein
# Mausereignis erzeugen.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/sonde.lyx" <<'LYX'
import std.lyxvision.drivers;
import std.lyxvision.types;
import std.lyxvision.consts;

fn main(): int64 {
  var i: int64 := 0;
  while (i < 12) {
    var e: TEvent := GetKeyEvent();
    if (e.what == 0) { return 0; }
    Print("E ", e.what, " ", e.buttons, " ", e.whereX, " ", e.whereY, " ", e.keyCode, "\n");
    i += 1;
  }
  return 0;
}
LYX
"$LYXC" --std-path="$REPO" "$T/sonde.lyx" -o "$T/sonde" > "$T/build.log" 2>&1
if [ ! -x "$T/sonde" ]; then
  echo "FAIL Sonde uebersetzt nicht:"; tail -5 "$T/build.log"; echo "--- 0 PASS, 1 FAIL"; exit 1
fi

# Jede Zeile: "what buttons whereX whereY keyCode"
# Felder mit "_" verbunden, Ereignisse mit ";" -- so passt eine Erwartung in
# ein Wort und die Tabelle unten bleibt lesbar.
ev() { printf "$1" | ( ulimit -v 2000000; timeout 10 "$T/sonde" ) | sed -n 's/^E //p' | tr ' ' '_' | tr '\n' ';' | sed 's/;$//'; }

# 1) Die Werte. evMouseDown=1, evMouseUp=2, evMouseMove=4 (std.lyxvision.types),
#    Knopfbits 1=links, 2=mitte, 4=rechts. Koordinaten 1-basiert wie gemeldet.
while read -r folge erwartet name; do
  got=$(ev "$folge")
  if [ "$got" = "$erwartet" ]; then pr ok "$name"
  else pr no "$name: erwartet '$erwartet', gemessen '$got'"; fi
done <<'FAELLE'
\033[<0;10;5M 1_1_10_5_0 Linksklick_Spalte10_Zeile5
\033[<1;4;9M 1_2_4_9_0 Mittelklick
\033[<2;3;7M 1_4_3_7_0 Rechtsklick
\033[<0;10;5m 2_1_10_5_0 Loslassen_ist_evMouseUp
\033[<32;20;11M 4_1_20_11_0 Bewegung_mit_gedrueckter_Taste
FAELLE

# 2) Gegenprobe: 'm' ist IMMER Loslassen, auch mit Knopfnummer 0 -- sonst
#    waere ein Loslassen von einem Druck nicht zu unterscheiden.
d=$(ev '\033[<0;1;1M'); u=$(ev '\033[<0;1;1m')
if [ "$d" != "$u" ]; then pr ok "Druck und Loslassen sind unterscheidbar ($d vs $u)"
else pr no "Druck und Loslassen melden dasselbe: $d"; fi

# 3) Das Rad (Bit 64). Bis #2860 ergab es absichtlich KEIN Ereignis, weil es
#    keinen Ereignistyp dafuer gab; seit #2860 kommt es als evMouseWheel (8)
#    mit der Richtung in buttons (mwUp 16, mwDown 32) durch. Die Richtung ist
#    das, was gemessen wird -- "irgendein Ereignis" waere hier blind.
got=$(ev '\033[<64;5;5M')
if [ "$got" = "8_16_5_5_0" ]; then pr ok "Rad nach oben: evMouseWheel mit mwUp ($got)"
else pr no "Rad nach oben: erwartet '8_16_5_5_0', gemessen '$got'"; fi
got=$(ev '\033[<65;5;5M')
if [ "$got" = "8_32_5_5_0" ]; then pr ok "Rad nach unten: evMouseWheel mit mwDown ($got)"
else pr no "Rad nach unten: erwartet '8_32_5_5_0', gemessen '$got'"; fi
# Beide Seiten: waagerechtes Rollen (Knopfnummer 2 und 3) hat die Bibliothek
# nicht -- es darf NICHT auf eine Richtung geraten werden, sonst rollt eine
# Liste bei jeder Wischbewegung.
got=$(ev '\033[<66;5;5M')
if [ -z "$got" ]; then pr ok "waagerechtes Rollen ergibt kein Ereignis (keine geratene Richtung)"
else pr no "waagerechtes Rollen ergibt '$got'"; fi

# 4) Gegenprobe: eine Mausmeldung darf keine Taste erzeugen. Vor dem Fix waren
#    es zehn, die erste mit cmQuit. keyCode steht im fuenften Feld.
got=$(ev '\033[<0;10;5M')
case "$got" in
  *";"*) pr no "Mausmeldung erzeugt mehrere Ereignisse: '$got'" ;;
  *_0)   pr ok "Mausmeldung erzeugt genau ein Ereignis, keyCode 0" ;;
  *)     pr no "Mausmeldung mit keyCode != 0: '$got'" ;;
esac

# 5) Gegenprobe: Tasten erzeugen kein Mausereignis (what muss evKeyDown=16
#    sein, Knopf und Koordinaten 0).
got=$(ev 'A')
if [ "$got" = "16_0_0_0_65" ]; then pr ok "Taste 'A' bleibt Taste, ohne Mausfelder"
else pr no "Taste 'A': erwartet '16_0_0_0_65', gemessen '$got'"; fi
got=$(ev '\033[A')
if [ "$got" = "16_0_0_0_328" ]; then pr ok "Pfeiltaste bleibt Taste (kbUp), ohne Mausfelder"
else pr no "Pfeil: erwartet '16_0_0_0_328', gemessen '$got'"; fi

# 6) Klick und Taste gemischt: beide kommen an, in dieser Reihenfolge.
got=$(ev '\033[<0;1;1MA')
if [ "$got" = "1_1_1_1_0;16_0_0_0_65" ]; then pr ok "Klick und Taste gemischt, Reihenfolge erhalten"
else pr no "gemischt: erwartet '1_1_1_1_0;16_0_0_0_65', gemessen '$got'"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: SGR-Mausmeldungen werden zu evMouse*-Ereignissen mit Knopf und Koordinaten (#2714)"
