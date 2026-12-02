#!/bin/bash
# Treiber- und Tastenbefunde aus einem Zug:
#
# #2736  Ein dauerhafter Lesefehler war von einer abgelaufenen VTIME-Frist
#        nicht unterscheidbar -- beide meldeten KEY_NONE, und die Schleife
#        drehte in genau den Zustand, den #2715 beheben sollte.
# #2737  EnableMouse hatte repoweit keinen Aufrufer. Die Mausauswertung aus
#        #2714 war damit zur Laufzeit wirkungslos.
# #2738  Raw-Mode loeschte nur ICANON und ECHO. Ctrl-C starb an SIGINT,
#        DoneDriver lief nicht, das Terminal blieb ohne Echo und ohne Cursor.
# #2743  kbBackSp stand auf 8; Terminals senden 0x7F.
# #2744  F11 und F12 fehlten in MapSequence und als Konstante.
#
# Gemessen wird die WIRKUNG: welcher Wert kommt an, welcher Prozesszustand
# entsteht, welche Bytes gehen hinaus. "Uebersetzt" ist bei lyxc kein Nachweis.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/ev.lyx" <<'LYX'
import std.lyxvision.drivers;
import std.lyxvision.types;
import std.lyxvision.consts;
fn main(): int64 {
  var i: int64 := 0;
  while (i < 8) {
    var e: TEvent := GetKeyEvent();
    if (e.what == 0) { Print("ENDE ", e.infoInt, "\n"); return 0; }
    if (e.what == evKeyDown) { Print("K ", e.keyCode, "\n"); }
    i += 1;
  }
  return 0;
}
LYX
if ! "$LYXC" --std-path="$REPO" "$T/ev.lyx" -o "$T/ev" > "$T/ev.log" 2>&1 || [ ! -x "$T/ev" ]; then
  echo "FAIL Sonde uebersetzt nicht:"; grep -iE 'error' "$T/ev.log" | head -3
  echo "--- 0 PASS, 1 FAIL"; exit 1
fi
k() { printf "$1" | ( ulimit -v 2000000; timeout 10 "$T/ev" ) | sed -n 's/^K //p' | tr '\n' ' ' | sed 's/ $//'; }

# ── #2743 / #2744: die Werte
while read -r folge erwartet name; do
  got=$(k "$folge")
  if [ "$got" = "$erwartet" ]; then pr ok "$name -> $erwartet"
  else pr no "$name: erwartet '$erwartet', gemessen '$got'"; fi
done <<'FAELLE'
\177 127 Backspace_0x7F_ist_kbBackSp
\010 8 Ctrl_H_bleibt_8_kbCtrlH
\033[3~ 339 Entfernen_ist_kbDel
\033[23~ 389 F11
\033[24~ 390 F12
\003 3 Ctrl_C_kommt_als_Byte_kbCtrlC
FAELLE

# Beide Seiten: Backspace und Entfernen muessen UNTERSCHEIDBAR sein. Vorher
# kamen beide als 127 an und die Verzweigung in InputLineProcessKey traf
# denselben Zweig.
bs=$(k '\177'); del=$(k '\033[3~')
if [ "$bs" != "$del" ]; then pr ok "Backspace ($bs) und Entfernen ($del) sind unterscheidbar"
else pr no "Backspace und Entfernen melden denselben Wert $bs"; fi

# Gegenprobe: 127 darf NICHT mehr als druckbares Zeichen gelten. Das prueft
# die Eingabezeile in der anderen Suite; hier nur, dass der Wert ankommt.

# ── #2736: Lesefehler beendet die Schleife
# stdin geschlossen -> read liefert EBADF, also < 0. Vorher meldete das
# KEY_NONE ("weiterdrehen"), die Schleife lief endlos.
( ulimit -v 2000000; timeout 8 "$T/ev" 0<&- ) > "$T/err.out" 2>/dev/null
rc=$?
got=$(sed -n 's/^ENDE //p' "$T/err.out" | tail -1)
if [ "$rc" = 0 ] && [ "$got" = "-4" ]; then
  pr ok "geschlossenes stdin: KEY_ERR (-4) gemeldet, Schleife endet (rc 0)"
elif [ "$rc" = 124 ]; then
  pr no "geschlossenes stdin: Programm haengt (rc 124) -- #2736 nicht behoben"
else
  pr no "geschlossenes stdin: rc $rc, infoInt '$got' (erwartet rc 0 und -4)"
fi

# ── #2737: Gegenprobe zuerst. In eine Pipe geschrieben waeren die
# Einschaltsequenzen Steuerzeichen in der Ausgabedatei.
cat > "$T/initdone.lyx" <<'LYX'
import std.lyxvision.main;
import std.lyxvision.drivers;
fn main(): int64 {
  Init();
  Done();
  PrintStr("FERTIG\r\n");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/initdone.lyx" -o "$T/initdone" > "$T/id.log" 2>&1 && [ -x "$T/initdone" ]; then
  ( ulimit -v 2000000; timeout 8 "$T/initdone" ) < /dev/null > "$T/pipe.out" 2>&1
  if grep -aq "1006h" "$T/pipe.out"; then
    pr no "Maus-Einschaltsequenz landet in der Pipe -- verfaelscht jede Ausgabedatei"
  else
    pr ok "keine Maus-Sequenz in der Pipe (nur an einem erkannten Terminal)"
  fi
else
  pr no "Init/Done-Sonde uebersetzt nicht: $(grep -iE 'error' "$T/id.log" | head -1)"
fi

# ── #2737 / #2738 am Pseudoterminal. Ohne python3 wird dieser Teil
# uebersprungen; die Faelle oben laufen ohne Terminal.
if command -v python3 >/dev/null 2>&1 && [ -x "$T/initdone" ]; then
cat > "$T/lauf.lyx" <<'LYX'
import std.lyxvision.main;
import std.lyxvision.drivers;
fn main(): int64 {
  Init();
  RunSimple();
  Done();
  PrintStr("FERTIG\r\n");
  return 0;
}
LYX
  if "$LYXC" --std-path="$REPO" "$T/lauf.lyx" -o "$T/lauf" > "$T/lauf.log" 2>&1 && [ -x "$T/lauf" ]; then
    cat > "$T/pty.py" <<'PY'
import os, pty, time, select, sys

def lauf(prog, eingabe, grenze=4.0):
    pid, fd = pty.fork()
    if pid == 0:
        os.execv(prog, [prog])
    time.sleep(0.3)
    if eingabe:
        os.write(fd, eingabe)
    out = b""
    ende = time.time() + grenze
    while time.time() < ende:
        r, _, _ = select.select([fd], [], [], 0.2)
        if not r:
            continue
        try:
            b = os.read(fd, 65536)
        except OSError:
            break
        if not b:
            break
        out += b
    try:
        os.close(fd)
    except OSError:
        pass
    status = None
    for _ in range(20):
        p, st = os.waitpid(pid, os.WNOHANG)
        if p:
            status = st
            break
        time.sleep(0.1)
    if status is None:
        os.kill(pid, 9)
        os.waitpid(pid, 0)
        return out, "haengt"
    if os.WIFSIGNALED(st):
        return out, "signal%d" % os.WTERMSIG(st)
    return out, "exit%d" % os.WEXITSTATUS(st)

out, st = lauf(sys.argv[1], b"\x03")
print("MAUS_EIN %d" % (b"?1006h" in out))
print("MAUS_AUS %d" % (b"?1006l" in out))
print("MARKE %d" % (b"FERTIG" in out))
print("STATUS %s" % st)
PY
    ( ulimit -v 4000000; timeout 40 python3 -I "$T/pty.py" "$T/lauf" ) > "$T/pty.out" 2>/dev/null
    v() { sed -n "s/^$1 //p" "$T/pty.out" | tail -1; }
    if [ "$(v MAUS_EIN)" = 1 ]; then
      pr ok "Pseudoterminal: InitDriver schaltet die Maus ein (?1006h)"
    else
      pr no "Pseudoterminal: keine Maus-Einschaltsequenz -- #2737 nicht behoben"
    fi
    if [ "$(v MAUS_AUS)" = 1 ]; then
      pr ok "Pseudoterminal: DoneDriver schaltet die Maus aus (?1006l)"
    else
      pr no "Pseudoterminal: keine Ausschaltsequenz -- die Shell bekaeme weiter Meldungen"
    fi
    # Der Kern von #2738: Ctrl-C darf den Prozess NICHT per Signal toeten,
    # sonst laeuft Done() nicht. Geprueft am Prozesszustand UND an der Marke.
    if [ "$(v STATUS)" = "exit0" ] && [ "$(v MARKE)" = 1 ]; then
      pr ok "Pseudoterminal: Ctrl-C beendet regulaer, Done() laeuft (exit 0, Marke erreicht)"
    else
      pr no "Pseudoterminal: Ctrl-C -> STATUS '$(v STATUS)', Marke '$(v MARKE)' (erwartet exit0 und 1)"
    fi
  else
    pr no "Pseudoterminal-Sonde uebersetzt nicht: $(grep -iE 'error' "$T/lauf.log" | head -1)"
  fi
else
  echo "SKIP Pseudoterminal-Teil: python3 fehlt"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Lesefehler endet, Maus wird ein- und ausgeschaltet, Ctrl-C laeuft durch Done() (#2736, #2737, #2738, #2743, #2744)"
