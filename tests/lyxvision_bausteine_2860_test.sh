#!/bin/bash
# #2860: Beim Durchlauf der Beispiele kam ein Teil der Bibliothek nicht vor --
# TListView, TCluster, TTerminal, TGroup als eigenstaendiger Behaelter und das
# Mausrad waren ohne Beispiel und ohne Test. Zwei der Bausteine waren dabei
# gar nicht bedienbar: TCluster legte enableMask auf 0 (also KEIN Knopf
# drueckbar, ohne Meldung), hatte keine Beschriftungen und ClusterDraw malte
# nur eine gefuellte Flaeche; das Mausrad verwarf der Treiber stumm.
#
# Geprueft wird der WEG: bewegt sich die Auswahl, kommt das Kommando an, rollt
# die Flaeche -- und die Gegenprobe, dass ein gesperrter Knopf NICHT gewaehlt
# wird und ein Rad ohne Richtung nichts tut.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
chk() { if [ "$2" = "$3" ]; then pr ok "$1 = '$3'"; else pr no "$1: erwartet '$2', gemessen '$3'"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# ── 1) Zustand der Bausteine ────────────────────────────────────────────────
cat > "$T/bau.lyx" <<'LYX'
import std.lyxvision.group;
import std.lyxvision.window;
import std.lyxvision.listview;
import std.lyxvision.cluster;
import std.lyxvision.terminal;
import std.lyxvision.view;
import std.lyxvision.types;
import std.lyxvision.consts;
import std.lyxvision.drivers;

fn main(): int64 {
  ScreenInit(80, 24);
  SetScreenSize(80, 24);

  // TListView mit mehr Eintraegen als Platz: 10 Eintraege, 6 Zeilen Flaeche
  // (also 4 sichtbare Zeilen).
  var lv: TListView := ListViewNew(2, 2, 20, 6, lvSingle);
  var i: int64 := 0;
  while (i < 10) {
    ListViewAddItem(lv, "Eintrag " + IntToStr(i));
    i += 1;
  }
  var top0: int64 := ListViewGetTopLine(lv);
  // Rad nach unten rollt, ohne den Fokus zu bewegen.
  var rRad: int64 := lv.HandleMouse(evMouseWheel, mwDown, 5, 4);
  var top1: int64 := ListViewGetTopLine(lv);
  var fokusNachRad: int64 := ListViewGetFocused(lv);
  lv.HandleMouse(evMouseWheel, mwUp, 5, 4);
  var top2: int64 := ListViewGetTopLine(lv);
  // Beide Seiten: am Anfang laesst sich nicht weiter nach oben rollen, und am
  // Ende nicht weiter nach unten.
  lv.HandleMouse(evMouseWheel, mwUp, 5, 4);
  var topOben: int64 := ListViewGetTopLine(lv);
  var k: int64 := 0;
  while (k < 20) {
    lv.HandleMouse(evMouseWheel, mwDown, 5, 4);
    k += 1;
  }
  var topUnten: int64 := ListViewGetTopLine(lv);
  // Ein Rad ohne bekannte Richtung tut nichts.
  var rRadFremd: int64 := lv.HandleMouse(evMouseWheel, 4, 5, 4);

  // TCluster als Radiogruppe
  var rad: TCluster := ClusterNew(30, 2, 16, 3, 0);
  ClusterSetMode(rad, cbRadio);
  ClusterAddButton(rad, "rot");
  ClusterAddButton(rad, "gruen");
  ClusterAddButton(rad, "blau");
  var rKlick: int64 := rad.HandleMouse(evMouseDown, 1, 31, 4);   // dritte Zeile
  var radSel: int64 := ClusterGetSelected(rad);
  var radM2: int64 := 0;
  if (ClusterIsButtonMarked(rad, 2)) { radM2 := 1; }
  var radM0: int64 := 0;
  if (ClusterIsButtonMarked(rad, 0)) { radM0 := 1; }
  // Taste waehlt ebenso
  rad.HandleKey(kbUp);
  var radNachTaste: int64 := ClusterGetSelected(rad);
  // Gesperrter Knopf: weder Maus noch Taste waehlen ihn
  ClusterDisableButton(rad, 0);
  var rGesperrt: int64 := rad.HandleMouse(evMouseDown, 1, 31, 2);
  var selGesperrt: int64 := ClusterGetSelected(rad);

  // TCluster als Mehrfachauswahl: Bits kippen einzeln
  var hak: TCluster := ClusterNew(30, 8, 16, 3, 0);
  ClusterSetMode(hak, cbCheck);
  ClusterAddButton(hak, "fett");
  ClusterAddButton(hak, "kursiv");
  hak.HandleMouse(evMouseDown, 1, 31, 8);
  hak.HandleMouse(evMouseDown, 1, 31, 9);
  var h0: int64 := 0;
  if (ClusterIsButtonMarked(hak, 0)) { h0 := 1; }
  var h1: int64 := 0;
  if (ClusterIsButtonMarked(hak, 1)) { h1 := 1; }
  hak.HandleMouse(evMouseDown, 1, 31, 8);        // nochmal: Haken geht weg
  var h0wieder: int64 := 0;
  if (ClusterIsButtonMarked(hak, 0)) { h0wieder := 1; }

  // TGroup als eigenstaendiger Behaelter mit Fokuskette ueber zwei Ebenen
  var aussen: TGroup := GroupNew(1, 1, 80, 23);
  var innen: TGroup := GroupNew(2, 2, 40, 10);
  GroupInsert(innen, lv);
  GroupInsert(innen, rad);
  GroupInsert(aussen, innen);
  GroupSetCurrent(aussen, innen);
  GroupSetCurrent(innen, lv);
  var tabInnen: int64 := GroupHandleKey(aussen, kbTab);
  var tabZiel: int64 := 0;
  if (GroupGetCurrent(innen) == rad) { tabZiel := 1; }

  // TTerminal: schreiben, rollen, neu zeichnen -- der Inhalt bleibt
  var t: TTerminal := TerminalCreate(50, 2, 20, 6);
  TerminalClear(t);
  TerminalWriteStr(t, "AAA\nBBB\nCCC\nDDD\nEEE\nFFF\nGGG\n");
  var startVor: int64 := t.startLine;
  TerminalScrollDown(t);
  var startNach: int64 := t.startLine;
  TerminalDraw(t);

  Print("\nERG top0=", top0, " rRad=", rRad, " top1=", top1,
        " fokusNachRad=", fokusNachRad, " top2=", top2,
        " topOben=", topOben, " topUnten=", topUnten, " rRadFremd=", rRadFremd,
        " rKlick=", rKlick, " radSel=", radSel, " radM2=", radM2, " radM0=", radM0,
        " radNachTaste=", radNachTaste, " rGesperrt=", rGesperrt,
        " selGesperrt=", selGesperrt,
        " h0=", h0, " h1=", h1, " h0wieder=", h0wieder,
        " tabInnen=", tabInnen, " tabZiel=", tabZiel,
        " startVor=", startVor, " startNach=", startNach,
        " cmBehandelt=", cmBehandelt, "\n");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/bau.lyx" -o "$T/bau" > "$T/bau.log" 2>&1 && [ -x "$T/bau" ]; then
  erg=$( ( ulimit -v 2000000; timeout 20 "$T/bau" < /dev/null ) 2>/dev/null \
         | sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' | grep -oE 'ERG .*' | tail -1 )
  w() { printf '%s' "$erg" | grep -oE "$1=[-0-9]+" | tail -1 | sed 's/.*=//'; }
  chk "#2860 Liste beginnt oben"                      "0" "$(w top0)"
  chk "#2860 Rad nach unten ist behandelt"            "$(w cmBehandelt)" "$(w rRad)"
  chk "#2860 und rollt eine Zeile"                    "1" "$(w top1)"
  chk "#2860 ohne den Fokus zu bewegen"               "0" "$(w fokusNachRad)"
  chk "#2860 Rad nach oben rollt zurueck"             "0" "$(w top2)"
  chk "#2860 am Anfang rollt es nicht weiter hinauf"  "0" "$(w topOben)"
  # 10 Eintraege, 4 sichtbare Zeilen -> letzte Seite beginnt bei 6
  chk "#2860 am Ende rollt es nicht weiter hinunter"  "6" "$(w topUnten)"
  chk "#2860 Rad ohne bekannte Richtung tut nichts"   "0" "$(w rRadFremd)"
  chk "#2860 Klick auf Radioknopf 2 ist behandelt"    "$(w cmBehandelt)" "$(w rKlick)"
  chk "#2860 und waehlt ihn aus"                      "2" "$(w radSel)"
  chk "#2860 der WERT steht auf Knopf 2"              "1" "$(w radM2)"
  # Radiogruppe: genau einer. Das ist die Gegenprobe zu "irgendeiner gesetzt".
  chk "#2860 und NUR auf Knopf 2"                     "0" "$(w radM0)"
  chk "#2860 Pfeil auf waehlt den vorigen"            "1" "$(w radNachTaste)"
  chk "#2860 gesperrter Knopf bleibt unbehandelt"     "0" "$(w rGesperrt)"
  chk "#2860 und die Auswahl bleibt stehen"           "1" "$(w selGesperrt)"
  chk "#2860 Mehrfachauswahl: Haken 0 gesetzt"        "1" "$(w h0)"
  chk "#2860 Mehrfachauswahl: Haken 1 gesetzt"        "1" "$(w h1)"
  chk "#2860 zweiter Klick nimmt den Haken weg"       "0" "$(w h0wieder)"
  chk "#2860 Tab wandert in der inneren Gruppe"       "$(w cmBehandelt)" "$(w tabInnen)"
  chk "#2860 und landet auf dem Cluster"              "1" "$(w tabZiel)"
  # Sieben Zeilen in eine Flaeche von sechs: der Puffer hat eine Zeile
  # hinaufgerollt, die Anzeige beginnt also bei 2. TerminalScrollDown rollt
  # zurueck -- der GEMESSENE Wert, nicht "irgendetwas hat sich geaendert".
  chk "#2860 Terminal rollt (startLine davor)"        "2" "$(w startVor)"
  chk "#2860 Terminal rollt (startLine danach)"       "1" "$(w startNach)"
else
  pr no "Sonde 'bau' uebersetzt nicht: $(grep -iE 'error' "$T/bau.log" | head -1)"
fi

# ── 2) Die Beispiele: uebersetzen und am Pseudoterminal bedienen ────────────
cat > "$T/pty.py" <<'PY'
import os, pty, time, select, sys, fcntl, termios, struct, signal, resource, re

def lauf(prog, chunks, grenze=8.0):
    pid, fd = pty.fork()
    if pid == 0:
        resource.setrlimit(resource.RLIMIT_AS, (1 << 31, 1 << 31))
        resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
        os.environ["TERM"] = "xterm-256color"
        os.execv(prog, [prog])
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
    out = b""
    ende = time.time() + grenze
    naechste = time.time() + 1.0
    i = 0
    while time.time() < ende:
        r, _, _ = select.select([fd], [], [], 0.1)
        if r:
            try:
                b = os.read(fd, 65536)
            except OSError:
                break
            if not b:
                break
            out += b
        if i < len(chunks) and time.time() >= naechste:
            os.write(fd, chunks[i])
            i += 1
            naechste = time.time() + 0.4
    try:
        os.close(fd)
    except OSError:
        pass
    try:
        os.kill(pid, signal.SIGKILL); os.waitpid(pid, 0)
    except OSError:
        pass
    return out.decode("utf-8", "replace")

def bild(roh, breite=80, hoehe=24):
    # Das letzte vollstaendige Bild: ScreenFlush setzt je Zeile den Cursor.
    g = [[" "] * breite for _ in range(hoehe)]
    x = y = 1
    i = 0
    while i < len(roh):
        c = roh[i]
        if c == "\x1b":
            m = re.match(r"\x1b\[([0-9;?]*)([A-Za-z])", roh[i:])
            if m:
                if m.group(2) == "H":
                    t = (m.group(1) or "1;1").split(";")
                    y = int(t[0] or 1)
                    x = int(t[1] or 1) if len(t) > 1 else 1
                i += m.end()
                continue
            i += 1
            continue
        if c in "\r\n":
            i += 1
            continue
        if 1 <= x <= breite and 1 <= y <= hoehe:
            g[y - 1][x - 1] = c
        x += 1
        i += 1
    return "\n".join("".join(z) for z in g)

prog = sys.argv[1]
was = sys.argv[2]
if was == "bausteine":
    # Rad nach unten (SGR 65), Klick auf den zweiten Radioknopf, F2, dann ESC
    roh = lauf(prog, [b"\x1b[<65;10;8M", b"\x1b[<0;31;7M\x1b[<0;31;7m", b"\x1b[12~", b"\x1b"])
elif was == "fenster":
    # Fenster an der Titelzeile fassen, bewegen, loslassen, dann ESC
    roh = lauf(prog, [b"\x1b[<0;20;5M", b"\x1b[<32;40;14M", b"\x1b[<0;40;14m", b"\x1b"])
else:
    roh = lauf(prog, [b"n", b"\x1b[B", b"\x1b"])
print("<<<BILD>>>")
print(bild(roh))
print("<<<ROH>>>")
print(roh.replace("\x1b", "<ESC>")[-400:])
PY

bsp_test() { # programm was marke pruefmuster beschreibung
  prog="$1"; was="$2"; muster="$3"; text="$4"
  out=$( ( ulimit -v 4000000; timeout 60 python3 -I "$T/pty.py" "$prog" "$was" ) 2>/dev/null )
  bild=$(printf '%s' "$out" | sed -n '/<<<BILD>>>/,/<<<ROH>>>/p')
  if printf '%s' "$bild" | grep -q "$muster"; then
    pr ok "$text"
  else
    pr no "$text -- Muster '$muster' fehlt im Bild"
    printf '%s\n' "$bild" | sed -n '2,8p' | sed 's/^/    /'
  fi
}

for bsp in lyxvision_bausteine lyxvision_terminal lyxvision_fenster; do
  if "$LYXC" --std-path="$REPO" "examples/lyxvision/$bsp.lyx" -o "$T/$bsp" > "$T/$bsp.log" 2>&1 \
     && [ -x "$T/$bsp" ]; then
    pr ok "#2860 Beispiel $bsp.lyx uebersetzt"
  else
    pr no "#2860 Beispiel $bsp.lyx uebersetzt NICHT: $(grep -iE 'error' "$T/$bsp.log" | head -1)"
  fi
done

if [ -x "$T/lyxvision_bausteine" ]; then
  # Die Liste und beide Cluster muessen im Bild stehen -- und zwar die Marken
  # der Cluster, nicht nur die Beschriftungen: ClusterDraw malte vor #2860 gar
  # keine Knoepfe.
  bsp_test "$T/lyxvision_bausteine" bausteine 'Alpha' "#2860 Bausteine-Beispiel zeigt die Liste"
  bsp_test "$T/lyxvision_bausteine" bausteine '(\*) rot\|( ) rot' "#2860 Bausteine-Beispiel zeigt die Radioknoepfe"
  bsp_test "$T/lyxvision_bausteine" bausteine '\[ \] fett\|\[x\] fett' "#2860 Bausteine-Beispiel zeigt die Mehrfachauswahl"
fi
if [ -x "$T/lyxvision_terminal" ]; then
  bsp_test "$T/lyxvision_terminal" terminal 'Zeile 2[0-9]' "#2860 Terminal-Beispiel schreibt in den Puffer"
fi
if [ -x "$T/lyxvision_fenster" ]; then
  bsp_test "$T/lyxvision_fenster" fenster 'Fenster 2' "#2860 Fenster-Beispiel zeigt zwei Fenster"
  bsp_test "$T/lyxvision_fenster" fenster '\[x\]' "#2859 Fenster-Beispiel zeigt das Schliessfeld"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Liste, Cluster, Terminal, Gruppenkette und Mausrad gefuehrt und im Beispiel (#2860)"
