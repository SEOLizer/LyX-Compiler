#!/bin/bash
# #2746  Jede Zeichenprimitive malte unmittelbar per ANSI-Folge, und keine
#        kannte ein Begrenzungsrechteck: wer zeichnete, zeichnete ueberall hin.
#        Ueberlappende Fenster uebermalten einander ohne Weg zurueck, ein
#        Fenster ueber den Rand hinaus schrieb in die Zeilen dahinter.
# #2739  Ein Bildaufbau kostete 3295 write-Syscalls fuer 3982 Bytes, weil
#        FillRect je Zelle ein PrintStr(" ") machte.
# #2719  TTextDevice war ein Stub: WriteStr ignorierte den String und zaehlte
#        stur bis 64, PutChar speicherte nichts.
# #2720  TTerminal hatte keinen Zeichenpuffer; TerminalDraw loeschte den
#        Inhalt, weil es nichts gab, woraus er herzustellen war.
#
# Die vier sind EIN Befund: es fehlte die Flaeche, auf der gezeichnet wird.
# Geprueft wird deshalb an der Flaeche -- am gerenderten Bild, am Zaehler der
# Syscalls und daran, dass Inhalt ein Neuzeichnen uebersteht.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# ── Flaeche: Ueberlappung, Begrenzung, Rand, UTF-8
cat > "$T/f.lyx" <<'LYX'
import std.lyxvision.drivers;
import std.lyxvision.consts;
fn main(): int64 {
  if (ScreenInit(20, 5) < 0) { PrintStr("KEINPUFFER\n"); return 1; }
  SetColors(colorWhite, colorBlue);
  WriteStr(1, 1, "ABCDE");
  WriteStr(3, 1, "XY");                    // Ueberlappung in der Flaeche
  ScreenSetClip(2, 2, 6, 2);
  WriteStr(1, 2, "0123456789");            // nur Spalten 2..6 duerfen ankommen
  ScreenResetClip();
  WriteStr(18, 3, "RANDUEBERLAUF");        // jenseits des Randes faellt weg
  WriteStr(1, 99, "AUSSERHALB");           // Zeile gibt es nicht
  WriteStr(1, 4, "┌──┐");                  // ein Zeichen, eine Spalte
  ScreenFlush();
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/f.lyx" -o "$T/f" > "$T/f.log" 2>&1 && [ -x "$T/f" ]; then
  ( ulimit -v 2000000; timeout 10 "$T/f" ) 2>/dev/null > "$T/f.bin"
  sed 's/\x1b\[[0-9;]*[A-Za-z]//g' "$T/f.bin" > "$T/f.txt"
  z() { sed -n "${1}p" "$T/f.txt"; }

  # Die Flaeche kommt als eine Zeile je Bildschirmzeile heraus, weil jede mit
  # einer Positionierung beginnt -- nach dem Entfernen der Sequenzen stehen
  # alle Zeilen hintereinander. Darum zeichenweise schneiden.
  alles=$(cat "$T/f.txt")
  zeile1=$(printf '%s' "$alles" | cut -c1-20)
  zeile2=$(printf '%s' "$alles" | cut -c21-40)
  zeile3=$(printf '%s' "$alles" | cut -c41-60)

  if [ "$(printf '%s' "$zeile1" | cut -c1-5)" = "ABXYE" ]; then
    pr ok "Ueberlappung: das zweite Schreiben ueberschreibt in der Flaeche (ABXYE)"
  else
    pr no "Ueberlappung: erwartet 'ABXYE', gemessen '$(printf '%s' "$zeile1" | cut -c1-5)'"
  fi

  if [ "$(printf '%s' "$zeile2" | cut -c1-8)" = " 12345  " ]; then
    pr ok "Begrenzungsrechteck: nur Spalten 2..6 kommen an"
  else
    pr no "Begrenzung: erwartet ' 12345  ', gemessen '$(printf '%s' "$zeile2" | cut -c1-8)'"
  fi

  if [ "$(printf '%s' "$zeile3" | cut -c18-20)" = "RAN" ]; then
    pr ok "Rand: der Ueberlauf faellt weg, statt in die Zeile dahinter zu gehen"
  else
    pr no "Rand: erwartet 'RAN' auf 18..20, gemessen '$(printf '%s' "$zeile3" | cut -c18-20)'"
  fi

  if grep -q AUSSERHALB "$T/f.txt"; then
    pr no "eine Zeile jenseits der Flaeche wurde gezeichnet"
  else
    pr ok "Schreiben jenseits der Flaeche faellt weg"
  fi

  if grep -q "┌──┐" "$T/f.txt"; then
    pr ok "mehrbyteige Zeichen belegen eine Zelle und kommen vollstaendig heraus"
  else
    pr no "UTF-8-Rahmenzeichen fehlen oder sind zerschnitten"
  fi

  if iconv -f UTF-8 -t UTF-8 "$T/f.bin" >/dev/null 2>&1; then
    pr ok "die Ausgabe der Flaeche ist gueltiges UTF-8"
  else
    pr no "die Ausgabe ist kein gueltiges UTF-8"
  fi
else
  pr no "Flaechen-Sonde uebersetzt nicht: $(grep -iE 'error' "$T/f.log" | head -1)"
fi

# ── #2739: EIN Schreibvorgang je Bild
if command -v strace >/dev/null 2>&1 && [ -x "$T/f" ]; then
  n=$( ( ulimit -v 2000000; strace -c -e trace=write "$T/f" 2>&1 >/dev/null ) \
       | awk '/ write$/ {print $(NF-1)}' | tail -1 )
  if [ -n "$n" ] && [ "$n" -le 2 ]; then
    pr ok "ein Bildaufbau kostet $n write-Syscall(e) (vorher 3295 fuer 3982 Bytes)"
  else
    pr no "write-Syscalls: '$n' (erwartet hoechstens 2) -- #2739 nicht behoben"
  fi
else
  echo "SKIP Syscallzaehlung: strace fehlt"
fi

# ── #2719: TTextDevice speichert wirklich
# Die Cursorpruefungen stehen in einer EIGENEN Sonde: sie benutzen nur
# Funktionen, die es vorher schon gab, und scheitern gegen den
# Vorgaengerstand deshalb am WERT (6/2 statt 4/1) und nicht am fehlenden
# TextDeviceGetLine. Fuenfter Fall dieser Art in dieser Reihe -- der Inhalt
# braucht den neuen Lesezugriff und steht darum in der zweiten Sonde.
cat > "$T/tdc.lyx" <<'LYX'
import std.lyxvision.textdevice;
import std.lyxvision.drivers;
import std.lyxvision.consts;
fn main(): int64 {
  var a: TTextDevice := TextDeviceNew(1, 1, 10, 3, 10, 3, 0);
  a := TextDeviceSetCursor(a, 2, 1);
  a := TextDeviceWriteStr(a, "AB");
  Print("CUR ", TextDeviceGetCursorX(a), " ", TextDeviceGetCursorY(a), "\n");
  var b: TTextDevice := TextDeviceNew(1, 1, 10, 3, 10, 3, 0);
  b := TextDeviceWriteStr(b, "");
  Print("LEER ", TextDeviceGetCursorX(b), " ", TextDeviceGetCursorY(b), "\n");
  return 0;
}
LYX
: > "$T/tdc.out"
if "$LYXC" --std-path="$REPO" "$T/tdc.lyx" -o "$T/tdc" > "$T/tdc.log" 2>&1 && [ -x "$T/tdc" ]; then
  ( ulimit -v 2000000; timeout 10 "$T/tdc" ) 2>/dev/null | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' > "$T/tdc.out"
else
  pr no "Cursor-Sonde uebersetzt nicht: $(grep -iE 'error' "$T/tdc.log" | head -1)"
fi
cv() { sed -n "s/^$1 //p" "$T/tdc.out" | tail -1; }
if [ "$(cv CUR)" = "4 1" ]; then
  pr ok "TextDevice: WriteStr bewegt den Cursor um die Stringlaenge (4/1)"
else
  pr no "TextDevice CUR: erwartet '4 1', gemessen '$(cv CUR)'"
fi
if [ "$(cv LEER)" = "0 0" ]; then
  pr ok "TextDevice: ein leerer String bewegt den Cursor nicht"
else
  pr no "TextDevice LEER: erwartet '0 0', gemessen '$(cv LEER)'"
fi

cat > "$T/td.lyx" <<'LYX'
import std.lyxvision.textdevice;
import std.lyxvision.drivers;
import std.lyxvision.consts;
fn main(): int64 {
  var b: TTextDevice := TextDeviceNew(1, 1, 10, 3, 10, 3, 0);
  b := TextDeviceWriteStr(b, "Hallo");
  Print("INHALT [", TextDeviceGetLine(b, 0), "]\n");
  b := TextDevicePutChar(b, 0, 1, "Z");
  Print("PUTCHAR [", TextDeviceGetLine(b, 1), "]\n");
  var c: TTextDevice := TextDeviceNew(1, 1, 10, 3, 10, 3, 0);
  c := TextDeviceWriteStr(c, "0123456789XY");
  Print("UMBRUCH [", TextDeviceGetLine(c, 0), "][", TextDeviceGetLine(c, 1), "]\n");
  var d: TTextDevice := TextDeviceNew(1, 1, 10, 2, 10, 2, 0);
  d := TextDeviceWriteStr(d, "eins\nzwei\ndrei");
  Print("ROLLEN [", TextDeviceGetLine(d, 0), "][", TextDeviceGetLine(d, 1), "]\n");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/td.lyx" -o "$T/td" > "$T/td.log" 2>&1 && [ -x "$T/td" ]; then
  ( ulimit -v 2000000; timeout 10 "$T/td" ) 2>/dev/null | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' > "$T/td.out"
  v() { sed -n "s/^$1 //p" "$T/td.out" | tail -1; }
  if [ "$(v INHALT)" = "[Hallo     ]" ]; then
    pr ok "TextDevice: geschriebener Text ist zurueckzulesen"
  else
    pr no "TextDevice INHALT: erwartet '[Hallo     ]', gemessen '$(v INHALT)'"
  fi
  if [ "$(v PUTCHAR)" = "[Z         ]" ]; then
    pr ok "TextDevice: PutChar speichert das Zeichen"
  else
    pr no "TextDevice PUTCHAR: erwartet '[Z         ]', gemessen '$(v PUTCHAR)'"
  fi
  if [ "$(v UMBRUCH)" = "[0123456789][XY        ]" ]; then
    pr ok "TextDevice: Umbruch an der Pufferbreite"
  else
    pr no "TextDevice UMBRUCH: gemessen '$(v UMBRUCH)'"
  fi
  if [ "$(v ROLLEN)" = "[zwei      ][drei      ]" ]; then
    pr ok "TextDevice: Rollen verschiebt den Inhalt wirklich"
  else
    pr no "TextDevice ROLLEN: gemessen '$(v ROLLEN)'"
  fi
else
  pr no "TextDevice-Sonde uebersetzt nicht: $(grep -iE 'error' "$T/td.log" | head -1)"
fi

# ── #2720: TTerminal uebersteht ein Neuzeichnen
cat > "$T/tm.lyx" <<'LYX'
import std.lyxvision.terminal;
import std.lyxvision.drivers;
import std.lyxvision.consts;
fn main(): int64 {
  if (ScreenInit(20, 6) < 0) { PrintStr("KEINPUFFER\n"); return 1; }
  var t: TTerminal := TerminalCreate(1, 1, 8, 3);
  t := TerminalPutChar(t, 65);
  t := TerminalPutChar(t, 66);
  ScreenFlush();
  PrintStr("|VOR|");
  t := TerminalDraw(t);
  ScreenFlush();
  PrintStr("|NACH|");
  t := TerminalSetCursor(t, 999, 999);
  Print("|KLEMM ", t.cursorY, " ", t.cursorX, "|");
  t := TerminalSetCursor(t, -9, -9);
  Print("|KLEMM2 ", t.cursorY, " ", t.cursorX, "|");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/tm.lyx" -o "$T/tm" > "$T/tm.log" 2>&1 && [ -x "$T/tm" ]; then
  ( ulimit -v 2000000; timeout 10 "$T/tm" ) 2>/dev/null | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' > "$T/tm.out"
  nach=$(sed 's/.*|VOR|//; s/|NACH|.*//' "$T/tm.out" | tr -d '\n')
  case "$nach" in
    AB*) pr ok "Terminal: der Inhalt uebersteht TerminalDraw (AB ist noch da)" ;;
    *)   pr no "Terminal: nach dem Neuzeichnen fehlt der Inhalt -- '$(printf '%s' "$nach" | cut -c1-12)'" ;;
  esac
  k=$(sed -n 's/.*|KLEMM \([0-9]* [0-9]*\)|.*/\1/p' "$T/tm.out" | tail -1)
  k2=$(sed -n 's/.*|KLEMM2 \([0-9]* [0-9]*\)|.*/\1/p' "$T/tm.out" | tail -1)
  # Beide Seiten der Klemmung -- ein Test auf nur eine Richtung waere auch von
  # einer Fassung erfuellt, die nach unten nicht klemmt.
  if [ "$k" = "2 7" ]; then
    pr ok "Terminal: SetCursor(999,999) klemmt auf 2/7"
  else
    pr no "Terminal: SetCursor(999,999) ergab '$k', erwartet '2 7'"
  fi
  if [ "$k2" = "0 0" ]; then
    pr ok "Terminal: SetCursor(-9,-9) klemmt auf 0/0"
  else
    pr no "Terminal: SetCursor(-9,-9) ergab '$k2', erwartet '0 0'"
  fi
else
  pr no "Terminal-Sonde uebersetzt nicht: $(grep -iE 'error' "$T/tm.log" | head -1)"
fi

# ── Der Rueckfall: ohne ScreenInit zeichnet alles weiter unmittelbar. Das ist
#    die EINE bewusste Doppelform, und sie gehoert gemessen -- sonst faellt
#    nicht auf, wenn sie bricht.
cat > "$T/dir.lyx" <<'LYX'
import std.lyxvision.drivers;
import std.lyxvision.consts;
fn main(): int64 {
  SetScreenSize(80, 24);
  WriteStr(3, 2, "AB");
  PrintStr("\n");
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/dir.lyx" -o "$T/dir" > "$T/dir.log" 2>&1 && [ -x "$T/dir" ]; then
  ( ulimit -v 2000000; timeout 10 "$T/dir" ) 2>/dev/null > "$T/dir.bin"
  if grep -aq $'\033\\[2;3HAB' "$T/dir.bin"; then
    pr ok "ohne ScreenInit zeichnet WriteStr weiter unmittelbar (Rueckfall)"
  else
    pr no "der Rueckfall ohne Flaeche zeichnet nicht: '$(cat -v "$T/dir.bin" | head -1)'"
  fi
else
  pr no "Rueckfall-Sonde uebersetzt nicht: $(grep -iE 'error' "$T/dir.log" | head -1)"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Zellflaeche mit Begrenzung und einem Schreibvorgang; TextDevice und Terminal speichern (#2746, #2739, #2719, #2720)"
