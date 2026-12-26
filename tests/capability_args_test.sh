#!/usr/bin/env bash
# tests/capability_args_test.sh — #1108: Capability-ARGUMENTE.
#
# Die Capability-EBENE selbst greift und ist anderswo abgedeckt: ohne `fs.read`
# bricht ein Dateizugriff zur Laufzeit mit SIGSYS ab, und ein erfundener
# Capability-NAME wird abgewiesen. Ungeprueft blieben die Argumente:
#
#   * `fs.read(zzz_arg: "x")` und `fs.read(pfad: "/tmp")` uebersetzten
#     kommentarlos — die Wertebereichspruefung sah nur bekannte Schluessel an
#     und fiel fuer alles andere auf "in Ordnung".
#   * `fs.read(path: "/tmp")` wird NICHT durchgesetzt: die Sandbox wirkt als
#     Ja/Nein. Eine Annotation, die eine Beschraenkung ausdrueckt und sie nicht
#     einhaelt, erzeugt eine Sicherheitszusage, die es nicht gibt.
#   * Die Bereichsform von PortSpec (§22) parste nicht.
#
# Geprueft wird deshalb, was der Compiler MELDET. Ein Test, der nur schaut, ob
# etwas uebersetzt, waere bei jedem dieser Punkte gruen gewesen — genau das war
# der Befund.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

# Uebersetzt NICHT, und die Meldung enthaelt den Text.
rejects() { # name, quelltext, erwartete meldung
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP/c"
  got=$("$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" 2>&1)
  if ! echo "$got" | grep -q "$3"; then
    echo "FAIL $1: nicht abgewiesen — '$(echo "$got" | grep -iE 'error|warning' | head -1)'"; FAIL=$((FAIL+1)); return
  fi
  if [ -f "$TMP/c" ]; then
    echo "FAIL $1: gemeldet, aber trotzdem uebersetzt"; FAIL=$((FAIL+1)); return
  fi
  echo "PASS $1 (abgewiesen)"; PASS=$((PASS+1))
}

# Uebersetzt, meldet dabei aber eine Warnung mit diesem Text.
warns() { # name, quelltext, erwarteter warntext
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP/c"
  got=$("$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" 2>&1)
  if [ ! -f "$TMP/c" ]; then
    echo "FAIL $1: uebersetzt nicht"; FAIL=$((FAIL+1)); return
  fi
  if echo "$got" | grep -q "$3"; then echo "PASS $1 (gewarnt)"; PASS=$((PASS+1))
  else echo "FAIL $1: keine Warnung — '$(echo "$got" | grep -iE 'warning' | head -1)'"; FAIL=$((FAIL+1)); fi
}

# Uebersetzt ohne Meldung zu den Capability-Argumenten.
quiet() { # name, quelltext
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP/c"
  got=$("$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" 2>&1)
  if [ ! -f "$TMP/c" ]; then
    echo "FAIL $1: uebersetzt nicht"; FAIL=$((FAIL+1)); return
  fi
  if echo "$got" | grep -qE "Capability-Argument|Capability nimmt"; then
    echo "FAIL $1: meldet etwas zu Argumenten, obwohl keine da sind"; FAIL=$((FAIL+1)); return
  fi
  echo "PASS $1 (still)"; PASS=$((PASS+1))
}

M='fn main(): int64 { return 0; }'

# --- 1. Argumentnamen werden geprueft ------------------------------------
rejects "erfundener Argumentname" \
  "@capabilities([fs.read(zzz_arg: \"x\"), system.exit])
$M" "unbekanntes Capability-Argument"

# Der Tippfehler aus dem Issue: `pfad` statt `path`. Er fiel doppelt nicht auf
# — nicht beim Uebersetzen, und zur Laufzeit ohnehin nicht.
rejects "Tippfehler pfad statt path" \
  "@capabilities([fs.read(pfad: \"/tmp\"), system.exit])
$M" "unbekanntes Capability-Argument"

rejects "Argument an einer Capability ohne Argumente" \
  "@capabilities([system.time(foo: 1), system.exit])
$M" "diese Capability nimmt keine Argumente"

rejects "falscher Schluessel an hardware.gpio" \
  "@capabilities([hardware.gpio(pinnummer: 4)])
$M" "unbekanntes Capability-Argument"

# Der Wertebereich wird weiterhin geprueft — die Namenspruefung darf ihn nicht
# verdraengen.
rejects "gueltiger Name, Wert ausserhalb des Bereichs" \
  "@capabilities([hardware.gpio(pin: 999)])
$M" "Pin ausserhalb"

# --- 2. Gueltige Namen werden als folgenlos gemeldet ----------------------
#
# #1173: `path:` an einer fs-Capability wird inzwischen DURCHGESETZT — der
# Codegen legt je genanntem Pfad eine eigene Landlock-Regel an. Die Warnung
# waere dort jetzt selbst falsch und ist deshalb entfallen; gemessen wird sie
# hier nur noch fuer die Argumente, die weiterhin folgenlos sind. Den
# Laufzeitnachweis fuehrt tests/caps_ffi_inference_test.sh.
# #4116: pin: und Rechnernamen haelt niemand -- abgewiesen statt gewarnt.
rejects "pin an hardware.gpio" \
  "@capabilities([hardware.gpio(pin: 4)])
$M" "pin: ist nicht durchsetzbar"

# --- 3. PortSpec: die Bereichsform aus §22 --------------------------------
quiet "PortSpec-Bereich parst" \
  "@capabilities([network.tcp.connect(host: \"10.0.0.1\":8000-9000), system.exit])
$M"

quiet "PortSpec Einzelport" \
  "@capabilities([network.tcp.connect(host: \"10.0.0.1\":8000), system.exit])
$M"

quiet "PortSpec Wildcard" \
  "@capabilities([network.tcp.connect(host: \"10.0.0.0/8\":*), system.exit])
$M"

for h in '\"example.com\"' '\"example.com\":8000' '\"10.0.0.0/40\"'; do
  h="${h//\\/}"
  rejects "host $h ist keine Adresse" \
    "@capabilities([network.tcp.connect(host: $h), system.exit])
$M" "nicht durchsetzbar"
done

for c in network.unix network.raw; do
  rejects "Rechnername an $c" \
    "@capabilities([$c(host: \"example.com\"), system.exit])
$M" "Rechnername ist nicht durchsetzbar"
done

rejects "pin in restrict" \
  "import std.io restrict [hardware.gpio(pin: 4)];
$M" "pin: ist nicht durchsetzbar"

rejects "Rechnername in restrict" \
  "import std.io restrict [network.tcp.connect(host: \"example.com\")];
$M" "Rechnername ist nicht durchsetzbar"

rejects "Rechnername in grant" \
  "import std.io grant [network.tcp.connect(host: \"example.com\")];
$M" "Rechnername ist nicht durchsetzbar"

rejects "PortSpec-Bereich verdreht" \
  "@capabilities([network.tcp.connect(host: \"a\":9000-8000)])
$M" "Endport liegt vor dem Startport"

# --- 4. Gegenproben -------------------------------------------------------
# Ohne Argumente darf nichts gemeldet werden; sonst waere jede Capability
# betroffen und die Meldung wertlos.
quiet "Capabilities ohne Argumente" \
  "@capabilities([fs.read, fs.write, system.exit, system.memory.heap])
$M"

quiet "gar keine Capability-Annotation" "$M"

# Der Capability-NAME wird weiterhin geprueft — die Argumentpruefung darf ihn
# nicht ueberdecken.
rejects "erfundene Capability" \
  "@capabilities([zzz.erfunden])
$M" "unbekannte Capability"

# --- #1826: Namen, die die Warnmeldung nennt, muessen deklarierbar sein ---
# Die lyxos-Warnung fuehrte ki.embed, ki.graph und audio als "abgebildet" auf.
# Sie ist die einzige Stelle, an der die Zuordnung Name -> CAPS-Bit
# nachschlagbar ist — wer daraus ablas und deklarierte, bekam
# "unbekannte Capability" und suchte den Fehler bei sich. Die Bits gab es
# laengst (16, 32, 512), nur die Namen fehlten: dieselbe Klasse wie #1797.
quiet "#1826 ki.embed ist deklarierbar" \
  "@capabilities([system.exit, ki.embed])
$M"
quiet "#1826 ki.graph ist deklarierbar" \
  "@capabilities([system.exit, ki.graph])
$M"
quiet "#1826 audio.mic ist deklarierbar" \
  "@capabilities([system.exit, audio.mic])
$M"

# #1873: audio.play GIBT es jetzt — mit einem EIGENEN Bit
# (LBF_CAP_AUDIO_PLAY = 1024). Bis dahin stand hier die Gegenprobe, dass der
# Name abgewiesen wird; die Begruendung dafuer war nie "Wiedergabe ist
# gefaehrlich", sondern "es gibt nur ein Bit, und ein zweiter Name darauf
# wuerde beim Anmelden der Wiedergabe still das Mikrofon miterlauben".
#
# Diese Pruefung setzte damit voraus, dass die Luecke offen bleibt — sie waere
# rot geworden, sobald jemand das Bit anlegt. Geblieben ist die Aussage, auf
# die es ankommt: die beiden Namen duerfen NICHT dasselbe Recht bedeuten. Das
# misst tests/capability_io_tty_test.sh am Erzeugnis (verschiedene Abbilder).
quiet "#1873 audio.play ist deklarierbar" \
  "@capabilities([system.exit, audio.play])
$M"

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
test "$FAIL" -eq 0
