#!/usr/bin/env bash
# tools/testzeit.sh — Messsonde: ruft ein Testskript auf und protokolliert die
# Laufzeit, ohne das Urteil zu veraendern.
#
# Anlass: `make test` ist ein einziges serielles Rezept mit 666 Testaufrufen und
# braucht 81 Minuten (gemessen 2026-12-03). Welche Tests die Zeit verbrauchen,
# war unbekannt — die `timeout`-Budgets im Bestand (1200 s, 900 s, 600 s) sind
# Obergrenzen und KEINE Laufzeiten. Eine Probe von 40 Tests zeigte, warum die
# Frage zaehlt: ein einzelner Test (arm_cm_laufzeit) brauchte 114,7 s von 150 s,
# alle uebrigen 38 lagen unter 1,8 s.
#
# Diese Sonde aendert nichts am Urteil: Rueckgabewert, stdout und stderr des
# Testskripts gehen unveraendert durch. Sie schreibt nur eine Zeile nach
# $TESTZEIT_DATEI (Vorgabe build/testzeiten.tsv):
#
#     <ms>\t<rc>\t<pfad>
#
# Verwendung aus dem Makefile ueber $(TESTRUNNER):
#
#     make test TESTRUNNER="bash tools/testzeit.sh"
#
# Ohne die Variable bleibt `bash` der Laeufer, die Sonde haengt also an keinem
# Pfad des Normalbetriebs.

set -u

ZIEL="${TESTZEIT_DATEI:-build/testzeiten.tsv}"
mkdir -p "$(dirname "$ZIEL")"

_anfang=$(date +%s%N)
bash "$@"
_rc=$?
_ende=$(date +%s%N)

# Eine Zeile, ein Schreibvorgang: >> ist bei Zeilen unter PIPE_BUF auch bei
# parallelen Schreibern atomar, die Datei bleibt also unter `xargs -P` lesbar.
printf '%d\t%d\t%s\n' "$(( (_ende - _anfang) / 1000000 ))" "$_rc" "$1" >> "$ZIEL"

# TESTZEIT_WEITER=1 schluckt den Rueckgabewert, damit ein Messlauf nicht beim
# ersten roten Test abbricht und die halbe Rangliste fehlt. AUSDRUECKLICH und
# nur fuer den Messlauf: ohne die Variable urteilt der Lauf unveraendert. Das
# Urteil geht dabei nicht verloren, es wandert in die dritte Spalte der
# Protokolldatei -- `awk -F'\t' '$2 != 0'` nennt jeden roten Test.
if [ "${TESTZEIT_WEITER:-0}" = "1" ]; then
  [ $_rc -eq 0 ] || echo "TESTZEIT: rot (rc=$_rc) $1 -- Lauf geht weiter" >&2
  exit 0
fi

exit $_rc
