#!/usr/bin/env bash
# tests/run_parallel.sh — faehrt die Tests des Ziels `test` nebenlaeufig.
#
# Anlass: `make test` war ein einziges Makefile-Rezept mit 667 Testaufrufen
# hintereinander. Gemessen am 2026-12-03 auf 8 Kernen: 23,5 Minuten
# Wanduhrzeit bei 23,3 Minuten Summe der Einzelzeiten — die Maschine lief also
# auf einem Kern. Make kann das nicht parallelisieren, weil alles EIN Ziel ist.
#
# Zwei Toepfe, beide aus einer eingecheckten Liste:
#   tests/liste-seriell.txt   zuerst, einzeln, mit Grund je Zeile
#   tests/liste-parallel.txt  danach, $JOBS Stueck gleichzeitig
#
# URTEIL WIE VORHER: ein Test ist rot, wenn sein Rueckgabewert nicht 0 ist.
# Genau so hat Make geurteilt (jede Rezeptzeile ohne `-`), die Urteilskraft
# aendert sich hier also nicht. Was sich aendert: der Lauf BRICHT NICHT beim
# ersten roten Test AB, sondern meldet am Ende alle. Wer das alte Verhalten
# braucht, setzt TEST_FAILFAST=1.
#
# Stellschrauben:
#   TEST_JOBS=<n>      Gleichzeitige Tests (Vorgabe: physische Kerne)
#   TEST_FILTER=<text> Nur Tests, deren Pfad <text> enthaelt
#   TEST_FAILFAST=1    Beim ersten roten Test abbrechen
#   TEST_LOGDIR=<pfad> Wohin die Einzelprotokolle (Vorgabe build/test-logs)
#   TEST_TIMEOUT=<s>   Deckel je Test (Vorgabe 900); rc 124 heisst "haengt"

set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1

# Vorgabe: die PHYSISCHEN Kerne, nicht `nproc`. Diese Maschine hat 8 logische
# Kerne bei 2 Threads je Kern, also 4 physische -- `nproc` bucht damit doppelt
# ueber. Gemessen am 2026-12-03 (669 Tests, Vorstand seriell 23,5 min):
#
#   Jobs   Wanduhrzeit        Urteil                    Rechenzeit
#      1   23,5 min           --                          1396 s
#      4   12,0 min           669 PASS, 0 FAIL            2133 s
#      8   11,7 / 14,0 min    1 bzw. 5 rot, alle rc 124   3321 / 4302 s
#
# Die roten Tests bei 8 Jobs sind kein Befund: sie vergleichen Exit-Codes von
# Erzeugnissen, die unter `timeout` laufen, und melden bei rc 124 "nicht
# geblockt". Ueberbuchung verdreifacht die Rechenzeit, die Frist reisst, und
# der Lauf meldet je Durchgang ANDERE Tests rot -- als Nachweis wertlos.
# Mehr Jobs als physische Kerne kaufen hier also keine Zeit, sondern
# Flackern.
JOBS="${TEST_JOBS:-$(lscpu -p=Core,Socket 2>/dev/null | grep -v '^#' | sort -u | grep -c . || nproc)}"
[ "${JOBS:-0}" -ge 1 ] 2>/dev/null || JOBS=1

FILTER="${TEST_FILTER:-}"
LOGDIR="${TEST_LOGDIR:-build/test-logs}"
ERGEBNIS="$LOGDIR/ergebnis.tsv"

# Eine Liste einlesen: erste Spalte ist der Aufruf (Argumente eingeschlossen),
# alles ab dem ersten Tabulator ist Beschriftung bzw. Grund.
liste_lesen() {
  local datei="$1"
  [ -f "$datei" ] || { echo "FEHLT: $datei" >&2; return 1; }
  while IFS= read -r zeile; do
    case "$zeile" in ''|\#*) continue ;; esac
    zeile="${zeile%%	*}"
    [ -z "$zeile" ] && continue
    if [ -n "$FILTER" ]; then
      case "$zeile" in *"$FILTER"*) ;; *) continue ;; esac
    fi
    printf '%s\n' "$zeile"
  done < "$datei"
}

# Ein Test: aufrufen, Zeit nehmen, Protokoll und Urteil ablegen.
# Wird auch von xargs aufgerufen, darum als eigener Modus dieses Skripts.
if [ "${1:-}" = "--einer" ]; then
  shift
  aufruf="$*"
  skript="${aufruf%% *}"
  name="$(printf '%s' "$skript" | sed -e 's|^tests/||' -e 's|/|__|g' -e 's|\.sh$||')"
  log="$LOGDIR/$name.log"
  anfang=$(date +%s%N)
  # Eigenes TMPDIR je Test: die Tests legen ihre Dateien ueber `mktemp` ab
  # (647 von 670), ein eigener Baum macht die Trennung aber unabhaengig von
  # dieser Zusicherung und laesst sich nach einem roten Test nachsehen.
  # AUSDRUECKLICH mit `bash` davor, genau wie das alte Rezept: die Testskripte
  # tragen ueberwiegend kein Ausfuehrungsrecht. Ohne das Praefix endeten 101 von
  # 668 mit rc=126 ("Keine Berechtigung") -- sie waren rot, ohne gelaufen zu
  # sein, und der Lauf sah nach 101 Regressionen aus.
  # Deckel je Test. Ohne ihn frisst ein EINZIGER haengender Test den ganzen
  # Lauf: auf dem CI-Laeufer lief `test` zweimal in die 90-Minuten-Grenze und
  # wurde abgebrochen ("The operation was canceled", Waise `srv`), ohne dass
  # das Protokoll den Namen des haengenden Tests nannte -- genau die Lage, die
  # CLAUDE.md als "zweimal 40 Minuten verloren" fuehrt. Mit Deckel ist der
  # Haenger ein roter Test MIT NAMEN, und der Rest des Laufs wird fertig.
  # rc 124 = Deckel gerissen; die Meldung sagt es ausdruecklich, damit es
  # niemand fuer einen gewoehnlichen Fehlschlag haelt.
  TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/lyxtest-$name-XXXXXX")" \
    timeout --kill-after=30 "${TEST_TIMEOUT:-900}" bash -c "bash $aufruf" > "$log" 2>&1
  rc=$?
  ende=$(date +%s%N)
  ms=$(( (ende - anfang) / 1000000 ))
  printf '%d\t%d\t%s\t%s\n' "$ms" "$rc" "$skript" "$log" >> "$ERGEBNIS"
  if [ "$rc" -ne 0 ]; then
    if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then
      printf 'FAIL  %-58s rc=%-3d %s  (HAENGT: ueber %ss, abgebrochen)\n' \
        "$skript" "$rc" "$log" "${TEST_TIMEOUT:-900}"
    else
      printf 'FAIL  %-58s rc=%-3d %s\n' "$skript" "$rc" "$log"
    fi
    [ "${TEST_FAILFAST:-0}" = "1" ] && touch "$LOGDIR/.abbruch"
  fi
  exit 0
fi

# --nurzaehlen: die Listen lesen und zaehlen, ohne einen Test zu starten.
# Gebraucht von tests/schnellziel_teilmenge_test.sh, das belegen muss, dass
# TEST_FILTER die Menge wirklich verkleinert -- ohne dafuer einen zweiten,
# verschachtelten Testlauf anzustossen.
if [ "${1:-}" = "--nurzaehlen" ]; then
  printf 'seriell\t%d\nparallel\t%d\n' \
    "$(liste_lesen tests/liste-seriell.txt | grep -c .)" \
    "$(liste_lesen tests/liste-parallel.txt | grep -c .)"
  exit 0
fi

# #3794: ein zweiter Lauf auf demselben Verzeichnis loeschte die Protokolle des
# ersten. Die Sperre liegt NEBEN dem Verzeichnis (darin wuerde sie mitgeloescht).
# fd 9 wird an die Kinder nicht weitergegeben (9>&-): ein von einem Test
# zurueckgelassener Dienst hielte die Sperre sonst ueber den Lauf hinaus.
mkdir -p "$(dirname "$LOGDIR")"
exec 9>"${LOGDIR%/}.lock"
if ! flock -n 9; then
  echo "FEHLER: in $LOGDIR schreibt schon ein Lauf. Warten oder TEST_LOGDIR=<anderes> setzen." >&2
  exit 1
fi

# Erst HIER aufraeumen, nicht im Kopf: jeder Kindprozess durchlaeuft dieses
# Skript ebenfalls (Modus --einer, oben). Stand das Loeschen vor der Abzweigung,
# raeumte das erste Kind das Verzeichnis unter seinen Geschwistern weg -- in der
# Rauchprobe kamen so 6 von 14 Ergebnissen an, und zwar OHNE Fehlermeldung ueber
# die fehlenden acht.
rm -rf "$LOGDIR"
mkdir -p "$LOGDIR"
: > "$ERGEBNIS"

echo "=== Testlauf: $JOBS gleichzeitig, Protokolle unter $LOGDIR"
[ -n "$FILTER" ] && echo "=== Filter: $FILTER"

# --- 1) Paralleler Topf -----------------------------------------------------
liste_lesen tests/liste-parallel.txt > "$LOGDIR/.parallel"
n_p=$(grep -c . "$LOGDIR/.parallel")
echo "=== parallel: $n_p Tests"
# -I{} haelt eine Zeile zusammen; der Aufruf kann Argumente tragen.
xargs -a "$LOGDIR/.parallel" -P "$JOBS" -I{} "$0" --einer {} 9>&-

# --- 2) Serieller Topf, auf ruhiger Maschine --------------------------------
# Diese Tests duerfen nicht nebenlaeufig urteilen; der Grund steht je Zeile in
# tests/liste-seriell.txt.
#
# Sie laufen ZULETZT, nicht zuerst. Gemessen 2026-12-03: lief der serielle Topf
# vorneweg, traf er die abklingende Last eines VORHERGEHENDEN Laufs -- 80 s
# nach dem Ende des Vorlaufs stand loadavg noch bei 7,15, und
# capability_signalfd meldete rc 124 ("der Filter laesst zu viel durch").
# Danach kommt nichts mehr, was Last erzeugt.
#
# Zusaetzlich wird gewartet, bis die Maschine wirklich ruhig ist. Die Wache
# dafuer gibt es schon: tests/lib/lastwache.sh zaehlt die laufbereiten Prozesse
# und den Takt (#2666). Gewartet wird begrenzt -- laeuft auf der Maschine etwas
# anderes, soll der Lauf nicht haengen, sondern das MIT GRUND sagen; die Tests
# urteilen dann unter Last und ihr Ergebnis ist entsprechend zu lesen.
. tests/lib/lastwache.sh
wartete=0
while ! lastwache_ruhig && [ "$wartete" -lt "${TEST_RUHE_WARTEN:-60}" ]; do
  [ "$wartete" -eq 0 ] && echo "=== warte auf eine ruhige Maschine: $LASTWACHE_GRUND"
  sleep 5; wartete=$((wartete+5))
done
if [ "$wartete" -gt 0 ]; then
  if lastwache_ruhig; then
    echo "=== Maschine ruhig nach ${wartete}s"
  else
    echo "=== WEITER OHNE RUHE nach ${wartete}s: $LASTWACHE_GRUND"
    echo "    Die Tests mit Grund 'zeiturteil' und 'zeitlimit' urteilen jetzt"
    echo "    unter Fremdlast -- ein rc 124 dort ist kein Befund."
  fi
fi

n_s=0
while IFS= read -r aufruf; do
  n_s=$((n_s+1))
  "$0" --einer "$aufruf" 9>&-
  [ -e "$LOGDIR/.abbruch" ] && { echo "ABBRUCH (TEST_FAILFAST=1)"; break; }
done < <(liste_lesen tests/liste-seriell.txt)
echo "=== seriell durch: $n_s"

# --- 3) Urteil --------------------------------------------------------------
echo "----"
gesamt=$(wc -l < "$ERGEBNIS")

rot=$(awk -F'\t' '$2 != 0' "$ERGEBNIS" | wc -l)
gruen=$(( gesamt - rot ))
summe=$(awk -F'\t' '{s+=$1} END{printf "%.0f", s/1000}' "$ERGEBNIS")
# Soll gegen Ist. Der Fehler, der diese Pruefung erzwungen hat, war still: ein
# Kindprozess raeumte das Protokollverzeichnis weg, 6 von 14 Ergebnissen kamen
# an, und das Urteil lautete "6 PASS, 0 FAIL" -- gruen ueber den Ausschnitt,
# den es kannte. Ein verlorener Test darf nicht als bestandener zaehlen.
soll=$(( n_s + ${n_p:-0} ))
if [ "$gesamt" -ne "$soll" ]; then
  echo "FEHLER: $soll Tests angestossen, aber nur $gesamt Ergebnisse protokolliert."
  echo "  Die fehlenden sind WEDER gruen noch rot -- sie haben nicht geurteilt."
  rot=$(( rot + soll - gesamt ))
fi

echo "=== Die zehn laengsten Tests:"
sort -t$'\t' -k1,1rn "$ERGEBNIS" | head -10 |
  awk -F'\t' '{printf "  %7.1fs  %s\n", $1/1000, $3}'

if [ "$rot" -gt 0 ]; then
  echo "=== Unerwartet rot ($rot):"
  sort -t$'\t' -k3,3 "$ERGEBNIS" | awk -F'\t' '$2 != 0 {printf "  %-58s rc=%-3d %s\n", $3, $2, $4}'
  # #3309: Das CI-Log trug bisher nur rc; das Protokoll lag unangesehen im
  # Artefakt. Jetzt steht je roter Test sein Ende im Lauf-Log (nacheinander,
  # nicht aus den Nebenlaeufen, damit sich die Ausgaben nicht vermischen).
  awk -F'\t' '$2 != 0 {print $4}' "$ERGEBNIS" | sort -u | while IFS= read -r protokoll; do
    [ -f "$protokoll" ] || continue
    echo "----- Ende von $protokoll (letzte 60 Zeilen):"
    tail -n 60 "$protokoll" | sed 's/^/    /'
    echo "----- Ende der Protokollausgabe"
  done
fi

echo "=== $gruen PASS, $rot FAIL (${gesamt} Tests, Rechenzeit ${summe}s)"
[ "$rot" -eq 0 ]
