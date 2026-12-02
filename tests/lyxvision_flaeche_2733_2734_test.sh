#!/bin/bash
# #2733  lyxvision erfragte die Terminalgroesse nie. InitDriver setzte 80 und
#        25 als Festwerte, GetScreenWidth/GetScreenHeight hatten im ganzen
#        Paket NULL Aufrufer, und 80x24 stand an sieben Stellen in fuenf Units
#        im Code. Gemessen war die Ausgabe bei 40x12, 80x24 und 120x40
#        buchstaeblich dieselbe: groesste angesprochene Spalte 47, Zeile 24.
#
# #2734  Keine Reaktion auf SIGWINCH. Nach einer Groessenaenderung lagen
#        Statuszeile und Fensterteile ausserhalb des Sichtbaren oder der neue
#        Platz blieb leer; ein Klick traf Views, die nicht mehr dort waren.
#
# Geprueft wird am Pseudoterminal: welche Spalten und Zeilen spricht die
# Anwendung an, nachdem sich die Groesse geaendert hat? Beide Richtungen --
# verkleinern darf nicht ueber den Rand schreiben, vergroessern muss den Platz
# nutzen. Ein Test, der nur prueft, dass das Programm nach SIGWINCH noch
# laeuft, waere auch vom alten Stand erfuellt: der ignorierte das Signal.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# ── #2733 ohne Terminal: die Abfrage muss scheitern und die Werte stehen lassen
cat > "$T/q.lyx" <<'LYX'
import std.lyxvision.drivers;
import std.lyxvision.consts;
fn main(): int64 {
  SetScreenSize(11, 7);
  var r: int64 := QueryScreenSize();
  Print("PIPE ", r, " ", GetScreenWidth(), " ", GetScreenHeight(), "\n");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/q.lyx" -o "$T/q" > "$T/q.log" 2>&1 && [ -x "$T/q" ]; then
  got=$( ( ulimit -v 2000000; timeout 10 "$T/q" ) 2>/dev/null | sed -n 's/^PIPE //p' | tail -1 )
  # Ohne tty: -1, und die vorher gesetzten Werte bleiben unveraendert. Ein
  # Rueckfall, der still 80x24 einsetzt, waere hier nicht zu unterscheiden --
  # darum 11x7 vorgeben und auf genau die pruefen.
  if [ "$got" = "-1 11 7" ]; then
    pr ok "ohne Terminal meldet QueryScreenSize -1 und laesst die Werte stehen"
  else
    pr no "ohne Terminal: erwartet '-1 11 7', gemessen '$got'"
  fi
else
  pr no "Abfrage-Sonde uebersetzt nicht: $(grep -iE 'error' "$T/q.log" | head -1)"
fi

# ── Die Festwerte sind aus dem Code verschwunden
# Gesucht sind ANNAHMEN ueber die Bildschirmgroesse, nicht jede 80 oder 24.
# Ausgenommen sind die benannten Rueckfallwerte (STD_BREITE, STD_HOEHE) und die
# Vorgaben des Rueckrollpuffers (TERM_BUFFER_*) -- die sind dokumentierte
# Standardwerte und keine Behauptung ueber den Schirm.
n=$(grep -nE ":= 80;|:= 24;|\(80 - w\)|\(24 - h\)|FillRect\(1, 1, 80, 24\)|FillRect\(1, 24, 80, 24\)" \
      std/lyxvision/*.lyx | grep -vE "STD_BREITE|STD_HOEHE|TERM_BUFFER" | wc -l)
if [ "$n" = 0 ]; then
  pr ok "keine Festwerte 80/24 mehr in den Zeichen- und Geometriestellen"
else
  pr no "$n Festwert-Stelle(n) uebrig: $(grep -nE ':= 80;|:= 24;|\(80 - w\)|\(24 - h\)' std/lyxvision/*.lyx | grep -vE 'STD_BREITE|STD_HOEHE|TERM_BUFFER' | head -2)"
fi

# ── Pseudoterminal: Abfrage, dann beide Richtungen der Aenderung
if ! command -v python3 >/dev/null 2>&1; then
  echo "SKIP Pseudoterminal-Teil: python3 fehlt"
  echo "--- $PASS PASS, $FAIL FAIL"
  [ "$FAIL" -eq 0 ] || exit 1
  exit 0
fi

cat > "$T/app.lyx" <<'LYX'
import std.lyxvision.main;
import std.lyxvision.drivers;
import std.lyxvision.group;
import std.lyxvision.view;
import std.lyxvision.types;
import std.lyxvision.consts;

fn main(): int64 {
  Init();
  var g: TGroup := GroupNew(1, 1, GetScreenWidth(), GetScreenHeight());
  GroupExecute(g);
  Done();
  Print("ENDGROESSE ", GetScreenWidth(), "x", GetScreenHeight(), "\r\n");
  return 0;
}
LYX
if ! "$LYXC" --std-path="$REPO" "$T/app.lyx" -o "$T/app" > "$T/app.log" 2>&1 || [ ! -x "$T/app" ]; then
  pr no "Anwendungs-Sonde uebersetzt nicht: $(grep -iE 'error' "$T/app.log" | head -1)"
  echo "--- $PASS PASS, $FAIL FAIL"
  exit 1
fi

cat > "$T/pty.py" <<'PY'
import os, pty, time, select, fcntl, termios, struct, signal, sys, re

def groesse(fd, cols, rows):
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))

def lese(fd, dauer):
    out = b""
    ende = time.time() + dauer
    while time.time() < ende:
        r, _, _ = select.select([fd], [], [], 0.1)
        if not r:
            continue
        try:
            b = os.read(fd, 200000)
        except OSError:
            break
        if not b:
            break
        out += b
    return out

def grenzen(t):
    pos = [(int(a), int(b)) for a, b in re.findall(r"\x1b\[(\d+);(\d+)H", t)]
    if not pos:
        return (0, 0)
    return (max(p[0] for p in pos), max(p[1] for p in pos))

ziel = sys.argv[1]
sc, sr, nc, nr = (int(x) for x in sys.argv[2:6])

pid, fd = pty.fork()
if pid == 0:
    os.execv(ziel, [ziel])
groesse(fd, sc, sr)
time.sleep(0.4)
start = lese(fd, 0.4).decode(errors="replace")
groesse(fd, nc, nr)
os.kill(pid, signal.SIGWINCH)
time.sleep(0.5)
nach = lese(fd, 1.0).decode(errors="replace")
os.write(fd, b"\x1b")
rest = lese(fd, 1.5).decode(errors="replace")
try:
    os.close(fd)
except OSError:
    pass
try:
    os.kill(pid, 9)
    os.waitpid(pid, 0)
except OSError:
    pass
sz, ss = grenzen(start)
z, sp = grenzen(nach)
m = re.search(r"ENDGROESSE (\d+)x(\d+)", nach + rest)
print("START_ZEILE %d" % sz)
print("NACH_ZEILE %d" % z)
print("ENDE %s" % (m.group(1) + "x" + m.group(2) if m else "?"))
PY

lauf() { ( ulimit -v 4000000; timeout 40 python3 -I "$T/pty.py" "$T/app" "$1" "$2" "$3" "$4" ) 2>/dev/null; }
w() { sed -n "s/^$1 //p" "$T/out.txt" | tail -1; }

# Startgroesse wird uebernommen: bei 120x40 muss das erste Bild 40 Zeilen
# ansprechen, nicht 24. Das ist #2733.
lauf 120 40 40 12 > "$T/out.txt"
if [ "$(w START_ZEILE)" = "40" ]; then
  pr ok "#2733: bei 120x40 spricht das Startbild 40 Zeilen an (vorher immer 24)"
else
  pr no "#2733: Startbild spricht $(w START_ZEILE) Zeilen an, erwartet 40"
fi
# Verkleinern: nach der Aenderung darf NICHTS jenseits von Zeile 12 kommen.
if [ "$(w NACH_ZEILE)" = "12" ]; then
  pr ok "#2734: nach dem Verkleinern auf 40x12 endet das Bild bei Zeile 12"
else
  pr no "#2734: nach dem Verkleinern werden $(w NACH_ZEILE) Zeilen angesprochen, erwartet 12"
fi
if [ "$(w ENDE)" = "40x12" ]; then
  pr ok "#2734: die Anwendung kennt danach die neue Groesse (40x12)"
else
  pr no "#2734: Endgroesse '$(w ENDE)', erwartet '40x12'"
fi

# Vergroessern: der neue Platz muss genutzt werden, sonst klebt das Bild in
# der Ecke. Beide Seiten -- ein Test nur auf "nicht ueber den Rand" waere von
# einer Fassung erfuellt, die nach dem Vergroessern klein bleibt.
lauf 40 12 120 40 > "$T/out.txt"
if [ "$(w NACH_ZEILE)" = "40" ]; then
  pr ok "#2734: nach dem Vergroessern auf 120x40 wird die neue Flaeche genutzt"
else
  pr no "#2734: nach dem Vergroessern nur $(w NACH_ZEILE) Zeilen, erwartet 40"
fi
if [ "$(w ENDE)" = "120x40" ]; then
  pr ok "#2734: die Anwendung kennt danach die neue Groesse (120x40)"
else
  pr no "#2734: Endgroesse '$(w ENDE)', erwartet '120x40'"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Terminalgroesse wird erfragt und eine Aenderung in beide Richtungen beantwortet (#2733, #2734)"
