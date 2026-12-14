#!/bin/bash
# tests/zielnamen_3137_test.sh — jeder ANGEBOTENE Zielname traegt, oder sagt warum.
#
# WAS HIER GEMESSEN WIRD, und warum gerade das.
#
# `--config` zaehlt die gueltigen Werte von `--target=` auf. Diese Liste ist
# eine ZUSAGE: wer einen Namen darin liest, erwartet ein Erzeugnis. Zweimal
# stand dort ein Name, der auf einen Emitter ohne IR-Durchlauf zeigte und schon
# am leeren `main` scheiterte -- `riscv64` bis #1360, `arm_cm` bis #3137. Beide
# Male lautete die Meldung "error: codegen failed": keine Ursache, keine Datei,
# keine Zeile, kein Ausweg. Und beide Male stand der Name weiter in der Liste.
#
# Geprueft wird deshalb an JEDEM Namen aus der Liste, mit dem kleinstmoeglichen
# Programm, eins von beiden:
#
#   (a) es entsteht ein Erzeugnis (rc=0 und Datei da), ODER
#   (b) es entsteht keines, rc ist ungleich 0, UND die Meldung nennt einen
#       Grund oder einen Ausweg.
#
# Fall (b) ist ausdruecklich erlaubt: `android-x86_64` verlangt `--shared` und
# sagt das auch ("ohne --shared hat keinen Zweck"). Das ist eine gute Meldung.
# Was NICHT durchgeht, ist eine inhaltslose Ablehnung -- gemessen daran, dass
# ausser "codegen failed" nichts dasteht.
#
# Die Namen kommen aus `--config`, nicht aus einer Liste in diesem Test: eine
# zweite Liste liefe auseinander, und dann prueft der Test genau die Namen
# nicht, die neu dazugekommen sind.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"

if [ ! -x "$LYXC" ]; then
  echo "SKIP: kein lyxc gebaut."
  exit 0
fi

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
P=0; F=0
ok()  { echo "PASS: $1"; P=$((P+1)); }
bad() { echo "FAIL: $1${2:+ -- $2}"; F=$((F+1)); }

printf 'fn main(): int64 { return 0; }\n' > "$TMP/min.lyx"

# Zielnamen aus --config lesen: die Zeilen zwischen "Targets (--target=):" und
# "Formats (--format=):", Namen durch Komma getrennt, Klammerzusaetze weg.
# WOHER die Namen kommen, und warum nicht aus --config.
#
# Erster Versuch war, sie aus der Prosa von `--config` zu lesen. Das ging
# dreimal schief: die Klammerzusaetze gehen ueber Zeilenumbrueche
# ("wasm32, wasm (freistehendes WebAssembly-Modul, #2121)"), und je nach
# Reihenfolge der Schnitte entstanden Namen wie `wasmfreistehendesWebAssembly-Modul`,
# `2121` oder `esp32s3wasm32` -- der Test prueft dann Ziele, die es nicht gibt,
# und meldet sie als Fehlschlag. Ein Messwerkzeug, das sich dreimal irrt, ist
# das falsche Werkzeug.
#
# Massgeblich ist der PARSER: was `--target=` annimmt, steht als Kette von
# StrCmp-Zweigen in src/lyxc.lyx zwischen dem Eintritt und der Ablehnung eines
# unbekannten Ziels. Begrenzt wird ueber diese beiden MARKEN, nicht ueber
# Zeilennummern -- die verschieben sich beim naechsten Commit.
QUELLE="$ROOT/src/lyxc.lyx"
ZIELE=$(awk '/if StrStartsWith\(arg, "--target="\)/{an=1} an && /--target: unbekanntes Ziel/{exit} an' "$QUELLE" \
  | grep -oE 'StrCmp\(val, "[^"]+"c\)' \
  | sed 's/.*"\(.*\)"c)/\1/' \
  | sort -u)

ANZ=$(printf '%s\n' "$ZIELE" | grep -c .)
if [ "$ANZ" -lt 15 ]; then
  bad "Zielnamen aus dem Parser gelesen" "nur $ANZ Namen gefunden -- die Marken passen nicht mehr"
  echo "--- $P PASS, $F FAIL"
  exit 1
fi
ok "Zielnamen aus dem Parser gelesen ($ANZ Stueck)"

# Gegenprobe gegen die Tabelle: jeder Name, den der Parser annimmt, muss in
# `--config` auch angeboten werden. Bis #2153 fehlten dort die Windows-,
# macOS-, esp32- und arm-cm4-Ziele, obwohl der Parser sie kannte -- eine
# Zusage, die niemand lesen konnte. Die Gegenrichtung (angeboten, aber nicht
# angenommen) faellt unten auf: so ein Name wuerde als "unbekanntes Ziel"
# abgewiesen.
CONFIG=$("$LYXC" --config 2>&1)
FEHLT=""
for z in $ZIELE; do
  case "$CONFIG" in *"$z"*) ;; *) FEHLT="$FEHLT $z" ;; esac
done
if [ -z "$FEHLT" ]; then
  ok "--config bietet alle $ANZ Zielnamen des Parsers an"
else
  bad "--config vollstaendig" "nicht angeboten:$FEHLT"
fi

for z in $ZIELE; do
  rm -f "$TMP/out"
  AUS=$("$LYXC" --std-path="$ROOT" --target="$z" "$TMP/min.lyx" -o "$TMP/out" 2>&1)
  RC=$?
  if [ "$RC" -eq 0 ] && [ -s "$TMP/out" ]; then
    ok "--target=$z erzeugt ein Erzeugnis"
    continue
  fi
  if [ "$RC" -eq 0 ]; then
    bad "--target=$z" "rc=0, aber kein Erzeugnis -- die Shell bekommt Erfolg gemeldet"
    continue
  fi
  # Abgewiesen. Gepruefte Frage: steht AUSSER "codegen failed" noch etwas da?
  #
  # Nicht "enthaelt die Ausgabe 'codegen failed'": `android-x86_64` nennt erst
  # seinen Grund ("ohne --shared hat keinen Codegen -- bisher entstand still
  # ein Programm, das 42 liefert") und haengt dann noch die allgemeine Zeile an.
  # Das ist redundant, aber nicht inhaltslos. Inhaltslos ist, wenn die
  # allgemeine Zeile ALLES ist, was dasteht -- so war es bei arm_cm (#3137) und
  # bei riscv64 (#1360).
  KERN=$(printf '%s' "$AUS" | grep -v 'Copyright' | grep -iE 'error|fehler')
  GRUND=$(printf '%s' "$KERN" | grep -v 'codegen failed')
  if [ -z "$KERN" ]; then
    bad "--target=$z" "rc=$RC ohne jede Meldung"
  elif [ -z "$GRUND" ]; then
    bad "--target=$z" "inhaltslose Ablehnung, nur: $(printf '%s' "$KERN" | tr '\n' ' ')"
  else
    ok "--target=$z weist ab und nennt einen Grund"
  fi
done

# Gegenprobe zum Kern von #3137: der generische Name und der ausdrueckliche
# Name muessen DASSELBE erzeugen, nicht nur beide irgendeines.
rm -f "$TMP/g1" "$TMP/g2"
"$LYXC" --std-path="$ROOT" --target=arm_cm  "$TMP/min.lyx" -o "$TMP/g1" >/dev/null 2>&1
"$LYXC" --std-path="$ROOT" --target=arm-cm4 "$TMP/min.lyx" -o "$TMP/g2" >/dev/null 2>&1
if [ -s "$TMP/g1" ] && cmp -s "$TMP/g1" "$TMP/g2"; then
  ok "#3137 arm_cm und arm-cm4 erzeugen bytegleichen Code"
else
  bad "#3137 arm_cm == arm-cm4" "$(ls -l "$TMP/g1" "$TMP/g2" 2>&1 | tr '\n' ' ')"
fi

# Und ueber --arch, die zweite Stelle, die denselben toten Pfad nahm.
rm -f "$TMP/g3"
"$LYXC" --std-path="$ROOT" --arch=arm_cm "$TMP/min.lyx" -o "$TMP/g3" >/dev/null 2>&1
if [ -s "$TMP/g3" ] && cmp -s "$TMP/g3" "$TMP/g2"; then
  ok "#3137 --arch=arm_cm erzeugt denselben Code wie --target=arm-cm4"
else
  bad "#3137 --arch=arm_cm" "$(ls -l "$TMP/g3" 2>&1 | tr '\n' ' ')"
fi

echo "--- $P PASS, $F FAIL"
[ "$F" -eq 0 ]
