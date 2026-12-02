#!/bin/bash
# #2713: GetKeyEvent las genau ein Byte. Jede Sondertaste beginnt mit ESC, und
# ESC wurde hart auf cmQuit abgebildet -- eine Pfeiltaste beendete also die
# Anwendung und schob danach die restlichen Bytes der Sequenz als einzelne
# Zeichen nach. kbUp=328 und die uebrigen Werte ueber 255 konnten nie entstehen.
#
# Gemessen wird der WERT, den GetKeyEvent liefert, nicht ob ueberhaupt ein
# Ereignis kommt: ein Test auf "es kam etwas" waere auch vor dem Fix gruen
# gewesen -- damals kamen drei Ereignisse statt einem.
#
# Beide Seiten: dass die richtigen Sequenzen die richtige Taste ergeben, wuerde
# auch ein Zerleger erfuellen, der zusaetzlich Unsinn meldet. Darum unten die
# Gegenproben, dass eine Mausmeldung KEINE Taste ergibt und dass die Bytes
# einer Sequenz NICHT mehr einzeln durchkommen.
#
# Die Sonde liest stdin; lyxvision gibt reines ANSI aus und liest ueber
# read(0, ...). Darum ist alles ohne Terminal messbar. Die Faelle, die an der
# Frist von VTIME haengen (einzelnes ESC am Terminal), brauchen ein
# Pseudoterminal -- das uebernimmt der python3-Teil am Ende.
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
  while (i < 16) {
    var e: TEvent := GetKeyEvent();
    if (e.what == 0) { Print("ENDE\n"); return 0; }
    // #2714: seit der Mausauswertung liefert GetKeyEvent auch Mausereignisse.
    // Hier interessieren nur TASTEN -- darum evKeyDown abfragen, statt jedes
    // Ereignis als Taste zu melden. Vorher stand hier ein unbedingtes Print;
    // damit setzte diese Suite voraus, dass die Luecke aus #2714 offen bleibt,
    // und wurde rot, sobald sie zuging.
    if (e.what == evKeyDown) {
      Print("K ", e.keyCode, "\n");
    } else {
      Print("M ", e.what, "\n");
    }
    i += 1;
  }
  return 0;
}
LYX

"$LYXC" --std-path="$REPO" "$T/sonde.lyx" -o "$T/sonde" > "$T/build.log" 2>&1
if [ ! -x "$T/sonde" ]; then
  echo "FAIL Sonde uebersetzt nicht:"; tail -5 "$T/build.log"
  echo "--- 0 PASS, 1 FAIL"; exit 1
fi

# #2743 hat kbDel von 127 auf 339 verschoben: 127 ist Backspace, was jedes
# heutige Terminal so sendet. Die Erwartung fuer `ESC [ 3 ~` steht deshalb auf
# 339 -- die 127 hier war der Wert, den #2743 als falsch nachgewiesen hat.
#
# Die Sonden benutzen absichtlich KEINE der mit #2713 neu eingefuehrten
# Konstanten (KEY_EOF, kbIns, kbShiftTab) und die Erwartungswerte stehen als
# Zahl in der Tabelle. Sonst scheiterte der Test gegen den Vorstand schon am
# Uebersetzen -- und ein Test, der am fehlenden Symbol rot wird, sagt nichts
# ueber das Verhalten aus.
#
# Liefert die gemeldeten Tastencodes einer Bytefolge als Zeile, z.B. "328"
codes() {
  printf "$1" | ( ulimit -v 2000000; timeout 10 "$T/sonde" ) \
    | sed -n 's/^K //p' | tr '\n' ' ' | sed 's/ $//'
}

# 1) Sondertasten ergeben GENAU EINEN Ereigniswert, und zwar den richtigen.
#    Die Erwartungswerte stehen in std/lyxvision/types.lyx.
while read -r folge erwartet name; do
  got=$(codes "$folge")
  if [ "$got" = "$erwartet" ]; then
    pr ok "$name -> $erwartet"
  else
    pr no "$name: erwartet '$erwartet', gemessen '$got'"
  fi
done <<'FAELLE'
\033[A 328 Pfeil_oben_kbUp
\033[B 336 Pfeil_unten_kbDown
\033[C 333 Pfeil_rechts_kbRight
\033[D 331 Pfeil_links_kbLeft
\033[H 327 Home_CSI_kbHome
\033[F 335 End_CSI_kbEnd
\033OA 328 Pfeil_oben_SS3
\033OH 327 Home_SS3
\033[1~ 327 Home_Tilde
\033[4~ 335 End_Tilde
\033[5~ 329 PgUp_kbPgUp
\033[6~ 337 PgDn_kbPgDn
\033[2~ 338 Einfuegen_kbIns
\033[3~ 339 Entfernen_kbDel
\033OP 315 F1_SS3
\033[11~ 315 F1_Tilde
\033[15~ 319 F5
\033[21~ 324 F10
\033[Z 353 Shift_Tab_kbShiftTab
\033[1;5A 328 Strg_Pfeil_oben_mit_Parametern
FAELLE

# 2) Gegenprobe: eine Sequenz darf NICHT mehr als Einzelzeichen durchkommen.
#    Vor dem Fix ergab ESC[A die Folge "27 91 65" -- genau das hier ist rot,
#    sobald der Zerleger ausfaellt.
got=$(codes '\033[A')
case " $got " in
  *" 27 "*|*" 91 "*|*" 65 "*) pr no "ESC[A liefert noch Rohbytes: '$got'" ;;
  *) pr ok "ESC[A liefert keine Rohbytes der Sequenz" ;;
esac

# 3) Gegenprobe: ASCII bleibt unveraendert.
got=$(codes 'A\tx')
if [ "$got" = "65 9 120" ]; then
  pr ok "ASCII unveraendert (A, Tab, x)"
else
  pr no "ASCII: erwartet '65 9 120', gemessen '$got'"
fi

# 4) Gegenprobe: eine SGR-Mausmeldung ergibt KEINE Taste. Vor #2713 waren es
#    zehn Pseudotasten, die erste davon ein Abbruch. Seit #2714 entsteht daraus
#    ein Mausereignis -- geprueft wird deshalb, dass keine TASTE entsteht, nicht
#    dass gar nichts entsteht. Die Werte des Mausereignisses selbst prueft
#    tests/lyxvision_maus_2714_test.sh.
got=$(codes '\033[<0;10;5M')
if [ -z "$got" ]; then
  pr ok "SGR-Mausmeldung ergibt keine Taste"
else
  pr no "SGR-Mausmeldung ergibt Tasten: '$got'"
fi
got=$(codes '\033[<0;10;5m')
if [ -z "$got" ]; then
  pr ok "SGR-Loslassen ergibt keine Taste"
else
  pr no "SGR-Loslassen ergibt Tasten: '$got'"
fi

# 5) Ein Byte, das einer unvollstaendigen Sequenz folgt, darf nicht verschluckt
#    werden -- dafuer ist der Rueckstellpuffer da.
got=$(codes '\033az')
if [ "$got" = "27 97 122" ]; then
  pr ok "ESC + 'a' + 'z': ESC einzeln, Folgezeichen erhalten"
else
  pr no "ESC+az: erwartet '27 97 122', gemessen '$got'"
fi
got=$(codes '\033[Bz')
if [ "$got" = "336 122" ]; then
  pr ok "Sequenz und Folgezeichen bleiben getrennt"
else
  pr no "ESC[Bz: erwartet '336 122', gemessen '$got'"
fi

# 6) Kein Tastendruck setzt mehr ein Kommando. Ob ESC beendet, entscheidet die
#    Ereignisschleife -- nicht der Treiber. Geprueft am Wert von e.command.
cat > "$T/sonde2.lyx" <<'LYX'
import std.lyxvision.drivers;
import std.lyxvision.types;
import std.lyxvision.consts;

fn main(): int64 {
  var i: int64 := 0;
  while (i < 8) {
    var e: TEvent := GetKeyEvent();
    if (e.what == 0) { return 0; }
    Print("C ", e.command, " W ", e.what, "\n");
    i += 1;
  }
  return 0;
}
LYX
"$LYXC" --std-path="$REPO" "$T/sonde2.lyx" -o "$T/sonde2" >> "$T/build.log" 2>&1
if [ -x "$T/sonde2" ]; then
  out=$(printf '\033q' | ( ulimit -v 2000000; timeout 10 "$T/sonde2" ) | tr '\n' ' ')
  # cmValid ist 0, evKeyDown ist 16
  if [ "$out" = "C 0 W 16 C 0 W 16 " ]; then
    pr ok "ESC und 'q' melden Tasten, kein Kommando (cmQuit bleibt der Schleife)"
  else
    pr no "ESC/'q' melden noch ein Kommando: '$out'"
  fi
else
  pr no "Sonde 2 uebersetzt nicht"
fi

# 7) Terminalpfad: am Pseudoterminal haengt die Trennung "einzelnes ESC" gegen
#    "Sequenzanfang" an der Frist aus VTIME. Ohne python3 wird dieser Teil
#    uebersprungen -- die Faelle oben laufen ohne Terminal.
if command -v python3 >/dev/null 2>&1; then
cat > "$T/sonde3.lyx" <<'LYX'
import std.lyxvision.drivers;
import std.lyxvision.types;
import std.lyxvision.consts;

fn main(): int64 {
  SetRawMode(1);
  var i: int64 := 0;
  while (i < 4) {
    var e: TEvent := GetKeyEvent();
    if (e.what == 0) { SetRawMode(0); return 0; }
    Print("K ", e.keyCode, "\r\n");
    i += 1;
  }
  SetRawMode(0);
  return 0;
}
LYX
  "$LYXC" --std-path="$REPO" "$T/sonde3.lyx" -o "$T/sonde3" >> "$T/build.log" 2>&1
  if [ -x "$T/sonde3" ]; then
    cat > "$T/pty.py" <<'PY'
import os, pty, time, select, sys

def codes(prog, chunks, grenze=3.0):
    pid, fd = pty.fork()
    if pid == 0:
        os.execv(prog, [prog])
    for data, delay in chunks:
        time.sleep(delay)
        os.write(fd, data)
    out = b""
    ende = time.time() + grenze
    while time.time() < ende:
        r, _, _ = select.select([fd], [], [], 0.2)
        if not r:
            continue
        try:
            b = os.read(fd, 4096)
        except OSError:
            break
        if not b:
            break
        out += b
    try:
        os.close(fd)
    except OSError:
        pass
    try:
        os.kill(pid, 9); os.waitpid(pid, 0)
    except OSError:
        pass
    werte = []
    for zeile in out.decode(errors="replace").replace("\r", "\n").split("\n"):
        if zeile.startswith("K "):
            werte.append(zeile[2:].strip())
    return " ".join(werte)

prog = sys.argv[1]
print("ATOMAR " + codes(prog, [(b"\x1b[A", 0.2)]))
print("EINZELN " + codes(prog, [(b"\x1b", 0.2), (b"X", 1.0)]))
PY
    ptyout=$( ( ulimit -v 4000000; timeout 40 python3 -I "$T/pty.py" "$T/sonde3" ) 2>/dev/null )
    atomar=$(echo "$ptyout" | sed -n 's/^ATOMAR //p')
    einzeln=$(echo "$ptyout" | sed -n 's/^EINZELN //p')
    if [ "$atomar" = "328" ]; then
      pr ok "Pseudoterminal: Pfeiltaste am Stueck -> kbUp"
    else
      pr no "Pseudoterminal: Pfeiltaste erwartet '328', gemessen '$atomar'"
    fi
    # Einzelnes ESC, dann nach 1 s ein 'X': die Frist laeuft ab, ESC wird als
    # ESC gemeldet, und das 'X' (88) kommt danach -- es darf nicht verschluckt
    # und ESC darf nicht als Sequenzanfang festgehalten werden.
    if [ "$einzeln" = "27 88" ]; then
      pr ok "Pseudoterminal: einzelnes ESC nach Frist -> kbEsc, Folgezeichen erhalten"
    else
      pr no "Pseudoterminal: erwartet '27 88', gemessen '$einzeln'"
    fi
  else
    pr no "Sonde 3 uebersetzt nicht"
  fi
else
  echo "SKIP Pseudoterminal-Teil: python3 fehlt"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: GetKeyEvent zerlegt Escape-Sequenzen; Sondertasten tragen ihre kb*-Werte (#2713)"
