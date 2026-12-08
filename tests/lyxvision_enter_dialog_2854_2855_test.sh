#!/bin/bash
# #2854: SetRawMode wollte IXON und ICRNL loeschen, die Maske (4294966271 =
# 0xFFFFFBFF) traf aber nur IXON. ICRNL blieb stehen, das Terminal wandelte CR
# in LF, und die Eingabetaste kam als 10 an -- kbEnter ist 13. Jede
# Enter-Bedienung war damit still tot: Menueeintrag, Dialog-OK, Knopf,
# Eingabefeld, Listenauswahl.
#
# #2855: DialogDraw zeichnete Rahmen und Hintergrund und endete dann. Die
# Kinder des Dialogs zeichnete es nicht -- dieselbe Luecke, die #2758 fuer
# TWindow.Draw geschlossen hat, eine Funktion daneben.
#
# Gemessen wird in beiden Faellen die WIRKUNG, nicht die Konstante:
#   - das ICRNL-Bit am Termios NACH Init (eine Pruefung der Maske gegen sich
#     selbst waere immer gruen),
#   - der Tastencode der Eingabetaste am Pseudoterminal,
#   - dass ein Menueeintrag mit cmQuit die Anwendung wirklich beendet,
#   - dass der Text eines Dialogkindes im Ausgabestrom steht.
# Beide Seiten: LF muss weiter als 10 ankommen (die Maske darf nicht
# stattdessen CR erzeugen), und ein Dialog OHNE Kinder darf den Text nicht
# zeigen.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# ---------------------------------------------------------------- 1) Termios
# Liest c_iflag per TCGETS vor und nach Init und gibt beide Werte aus. Die
# Bitwerte stehen als Zahl hier im Test, damit er auch gegen einen Stand
# uebersetzt, der keine neuen Konstanten kennt: ICRNL = 0x100 = 256,
# IXON = 0x400 = 1024.
cat > "$T/termios.lyx" <<'LYX'
import std.lyxvision.main;
import std.lyxvision.consts;
import std.lyxvision.types;
import std.lyxvision.drivers;

fn rd32(p: int64, off: int64): int64 {
  return peek8(p+off) + peek8(p+off+1)*256 + peek8(p+off+2)*65536 + peek8(p+off+3)*16777216;
}

fn main(): int64 {
  var buf: int64 := alloc(128);
  var rc1: int64 := sys_ioctl(0, 0x5401, buf);
  var vorher: int64 := rd32(buf, 0);
  Init();
  var rc2: int64 := sys_ioctl(0, 0x5401, buf);
  var nachher: int64 := rd32(buf, 0);
  Done();
  Print("RC ", rc1, " ", rc2, "\r\n");
  Print("IFLAG ", vorher, " ", nachher, "\r\n");
  Print("ICRNL ", nachher & 256, "\r\n");
  Print("IXON ", nachher & 1024, "\r\n");
  return 0;
}
LYX

# ------------------------------------------------------------------ 2) Tasten
cat > "$T/tasten.lyx" <<'LYX'
import std.lyxvision.main;
import std.lyxvision.consts;
import std.lyxvision.types;
import std.lyxvision.drivers;

fn main(): int64 {
  Init();
  var i: int64 := 0;
  while (i < 3) {
    var e: TEvent := GetKeyEvent();
    if (e.what == 0) { i := 3; }
    if (e.what == evKeyDown) {
      Print("K ", e.keyCode, "\r\n");
      i += 1;
    }
  }
  Done();
  return 0;
}
LYX

# ------------------------------------------------- 3) Menueeintrag mit cmQuit
# Eine vollstaendige Anwendung: F10 oeffnet, zweimal Pfeil ab steht auf
# "Beenden" (der Trenner wird uebersprungen), Enter muss die Schleife
# verlassen. Nur dann kommt die Zeile nach AppRun.
cat > "$T/app.lyx" <<'LYX'
import std.lyxvision.main;
import std.lyxvision.consts;
import std.lyxvision.types;
import std.lyxvision.view;
import std.lyxvision.group;
import std.lyxvision.window;
import std.lyxvision.menu;
import std.lyxvision.tapplication;

type TSonde = class extends TApplication {
  virtual fn InitMenuBar() {
    self.menuBar := new TMenuBar();
    var r: TRect := LayoutRect(self.layout, self.ixMenu);
    self.menuBar.Init(r.ax, r.ay, r.bx - r.ax + 1, r.by - r.ay + 1);
    var datei: TMenu := MenuNew("Datei");
    MenuAddItem(datei, "Nichts", 2001, 0, 0);
    MenuAddSeparator(datei);
    MenuAddItem(datei, "Beenden", cmQuit, 0, 0);
    MenuBarAddMenu(self.menuBar, datei);
  }
};

fn main(): int64 {
  var app: TSonde := new TSonde();
  AppInit(app);
  AppRun(app);
  AppDone(app);
  Print("BEENDET\r\n");
  return 0;
}
LYX

# ------------------------------------------------------- 4) DialogDraw-Kinder
# Braucht kein Terminal: lyxvision schreibt reines ANSI nach stdout, der Text
# des Kindes steht also im Strom, sobald er gezeichnet wird. MIT und OHNE Kind
# im selben Programm, damit nicht ein fehlender Lauf als Beleg durchgeht.
cat > "$T/dialog.lyx" <<'LYX'
import std.lyxvision.main;
import std.lyxvision.consts;
import std.lyxvision.types;
import std.lyxvision.view;
import std.lyxvision.group;
import std.lyxvision.window;
import std.lyxvision.dialog;
import std.lyxvision.statictext;

fn main(): int64 {
  Init();

  var leer: TDialog := DialogNew(2, 2, 30, 8, "Leer");
  DialogDraw(leer as TWindow);
  ScreenFlush();
  Print("\r\nTRENNER\r\n");

  var voll: TDialog := DialogNew(2, 12, 30, 8, "Voll");
  var st: TStaticText := StaticTextNew(voll.originX + 2, voll.originY + 2, 20, "KINDTEXT");
  GroupInsert(voll, st as TView);
  DialogDraw(voll as TWindow);
  ScreenFlush();
  Done();
  Print("\r\nFERTIG\r\n");
  return 0;
}
LYX

for n in termios tasten app dialog; do
  "$LYXC" --std-path="$REPO" "$T/$n.lyx" -o "$T/$n" > "$T/build_$n.log" 2>&1
  if [ ! -x "$T/$n" ]; then
    echo "FAIL Sonde $n uebersetzt nicht:"; tail -5 "$T/build_$n.log"
    echo "--- $PASS PASS, $((FAIL+1)) FAIL"; exit 1
  fi
done

# ---------------------------------------------------------------- Auswertung
if ! command -v python3 >/dev/null 2>&1; then
  echo "SKIP Pseudoterminal-Teil: python3 fehlt"
else
cat > "$T/pty.py" <<'PY'
import os, pty, time, select, sys, fcntl, termios, struct, signal, resource

def lauf(prog, chunks, grenze=6.0):
    pid, fd = pty.fork()
    if pid == 0:
        resource.setrlimit(resource.RLIMIT_AS, (1 << 31, 1 << 31))
        resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
        os.environ["TERM"] = "xterm-256color"
        os.execv(prog, [prog])
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
    out = b""
    ende = time.time() + grenze
    naechste = time.time() + 1.2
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
            naechste = time.time() + 0.5
    try:
        os.close(fd)
    except OSError:
        pass
    try:
        os.kill(pid, signal.SIGKILL); os.waitpid(pid, 0)
    except OSError:
        pass
    return out.decode(errors="replace").replace("\r", "\n")

def zeilen(text, kopf):
    # Init() und Done() schreiben Escape-Sequenzen ohne abschliessenden
    # Zeilenumbruch -- die erste Nutzzeile beginnt deshalb nicht am
    # Zeilenanfang. Darum suchen statt vergleichen.
    import re
    return [m.group(1).strip() for m in re.finditer(kopf + r" ([^\n]*)", text)]

termios_prog, tasten_prog, app_prog = sys.argv[1], sys.argv[2], sys.argv[3]

t = lauf(termios_prog, [])
for kopf in ("RC", "IFLAG", "ICRNL", "IXON"):
    w = zeilen(t, kopf)
    print(kopf + " " + (w[0] if w else "-"))

# CR, LF, 'a'
k = lauf(tasten_prog, [b"\r", b"\n", b"a"])
print("TASTEN " + " ".join(zeilen(k, "K")))

a = lauf(app_prog, [b"\x1b[21~", b"\x1b[B", b"\x1b[B", b"\r"])
print("MENUE " + ("BEENDET" if "BEENDET" in a else "OFFEN"))
PY
  out=$( ( ulimit -v 4000000; timeout 60 python3 -I "$T/pty.py" "$T/termios" "$T/tasten" "$T/app" ) 2>/dev/null )

  rc=$(echo "$out"    | sed -n 's/^RC //p')
  iflag=$(echo "$out" | sed -n 's/^IFLAG //p')
  icrnl=$(echo "$out" | sed -n 's/^ICRNL //p')
  ixon=$(echo "$out"  | sed -n 's/^IXON //p')
  tasten=$(echo "$out" | sed -n 's/^TASTEN //p')
  menue=$(echo "$out"  | sed -n 's/^MENUE //p')

  if [ "$rc" = "0 0" ]; then
    pr ok "TCGETS am Pseudoterminal liefert beide Male 0 (iflag $iflag)"
  else
    pr no "TCGETS fehlgeschlagen: '$rc' -- die folgenden Messungen sagen dann nichts"
  fi

  # #2854: der Defekt selbst. Vor dem Fix stand hier 256.
  if [ "$icrnl" = "0" ]; then
    pr ok "ICRNL ist nach Init geloescht (#2854)"
  else
    pr no "ICRNL steht nach Init noch: '$icrnl' (erwartet 0) -- CR kommt als LF (#2854)"
  fi

  # Beide Seiten: IXON war schon vorher geloescht, das muss so bleiben.
  if [ "$ixon" = "0" ]; then
    pr ok "IXON bleibt geloescht (Ctrl-S friert die Oberflaeche nicht ein)"
  else
    pr no "IXON steht nach Init noch: '$ixon' (erwartet 0)"
  fi

  # Die Wirkung: CR -> 13, LF -> 10, 'a' -> 97. Vor dem Fix: "10 10 97".
  if [ "$tasten" = "13 10 97" ]; then
    pr ok "CR -> 13 (kbEnter), LF -> 10, 'a' -> 97"
  else
    pr no "Tastencodes: erwartet '13 10 97', gemessen '$tasten'"
  fi

  # Der Weg, nicht das Ergebnis: ein Ergebnistest auf dem Bildschirm waere auch
  # vor dem Fix gruen gewesen (das Dropdown stand ja da).
  if [ "$menue" = "BEENDET" ]; then
    pr ok "Menueeintrag mit cmQuit beendet die Anwendung ueber Enter (#2854)"
  else
    pr no "Enter auf 'Beenden' beendet die Anwendung nicht: '$menue' (#2854)"
  fi
fi

# --------------------------------------------------------------- 5) #2855
dout=$( ( ulimit -v 2000000; timeout 20 "$T/dialog" ) 2>/dev/null )
vor=$(printf '%s' "$dout" | sed -n '1,/TRENNER/p')
nach=$(printf '%s' "$dout" | sed -n '/TRENNER/,$p')

if printf '%s' "$nach" | grep -q "KINDTEXT"; then
  pr ok "DialogDraw zeichnet das Kind des Dialogs (#2855)"
else
  pr no "DialogDraw zeichnet das Kind nicht -- 'KINDTEXT' fehlt im Strom (#2855)"
fi

# Beide Seiten: der Text darf nicht aus dem Rahmen oder aus dem Titel stammen,
# und der Dialog ohne Kind darf ihn nicht zeigen.
if printf '%s' "$vor" | grep -q "KINDTEXT"; then
  pr no "'KINDTEXT' steht schon beim Dialog OHNE Kind -- die Messung trifft nicht die Kinderkette"
else
  pr ok "Dialog ohne Kind zeigt den Text nicht (Gegenprobe)"
fi

# Der Rahmen muss weiter entstehen: ein DialogDraw, das nur noch die Kinder
# malt, waere von der Pruefung oben allein erfuellt.
if printf '%s' "$nach" | grep -q "Voll"; then
  pr ok "Rahmen mit Titel entsteht weiter"
else
  pr no "Titel 'Voll' fehlt -- DialogDraw zeichnet den Rahmen nicht mehr"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: ICRNL geloescht, Enter traegt 13 und beendet ueber den Menueeintrag; DialogDraw zeichnet die Kinder (#2854, #2855)"
