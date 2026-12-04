#!/usr/bin/env bash
# #2779  Die Zeit- und Taktmessungen standen in ZWEI Listen und wurden damit
#        zweimal beurteilt: in tests/liste-seriell.txt (gefahren von
#        `make test` neben 673 anderen Tests) und in tests/messung-tests.txt
#        (gefahren von `make test-messung`, das genau dafuer gemacht ist).
#
#        Gemessen an CI-Lauf 47323917068 zu PR #2778:
#          messung-Job  pass (1m6s)
#          test-Job     FAIL tests/crypto_konstantzeit_2096_test.sh rc=1
#        Gleiche Quellen, gleicher Lauf, gleiche Maschine. Der Unterschied ist
#        die Last. Die Lastwache laesst nur aus, wenn sie Last SIEHT, und ein
#        673-Test-Lauf auf einem geteilten Laeufer ist nicht durchgehend laut
#        genug -- also fiel das Urteil doch, gegen die Last des eigenen Laufs.
#
#        Beide Stellen im Bestand sagen, dass das nicht passieren soll:
#        der Makefile-Kommentar ("lassen sich dort aber selbst aus") und
#        ci.yml ("Darum laeuft die Gruppe auch getrennt von `test`").
#
# Dieser Waechter haelt fest, dass jedes Zeiturteil an GENAU EINER Stelle
# faellt. Er prueft die Richtung, die weh tut: kein Eintrag der Messliste darf
# zusaetzlich in einer Laeuferliste stehen.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

MESS="tests/messung-tests.txt"
if [ ! -f "$MESS" ]; then
  echo "FAIL $MESS fehlt"
  echo "--- 0 PASS, 1 FAIL"
  exit 1
fi

# ── 1) Keine Doppelung: Messliste gegen die Laeuferlisten
doppelt=""
while IFS= read -r t; do
  case "$t" in ''|\#*) continue ;; esac
  stem="${t%% *}"
  if grep -qE "^tests/$stem([[:space:]]|$)" tests/liste-*.txt 2>/dev/null; then
    doppelt="$doppelt $stem"
  fi
done < "$MESS"
if [ -z "$doppelt" ]; then
  ok "kein Eintrag der Messliste steht zusaetzlich in einer Laeuferliste"
else
  bad "doppelt beurteilt:$doppelt -- genau das war #2779"
fi

# ── 2) Die Messliste wird ueberhaupt gefahren
#
# Ohne diese Pruefung waere Teil 1 auch von einer LEEREN Messliste erfuellt --
# dann fiele das Urteil nirgends, und das ist schlimmer als zweimal.
if grep -q 'messung-tests\.txt' Makefile; then
  ok "ein Makefile-Ziel faehrt die Messliste"
else
  bad "kein Makefile-Ziel liest die Messliste -- dann urteilt niemand"
fi
n=$(grep -cvE '^[[:space:]]*(#|$)' "$MESS" || true)
if [ "${n:-0}" -ge 5 ]; then
  ok "die Messliste traegt $n Messungen"
else
  bad "die Messliste traegt nur ${n:-0} Eintraege -- ist das Urteil verschwunden?"
fi

# ── 3) Jeder Eintrag der Messliste bindet die Lastwache ein
#
# Ein Zeiturteil ohne Wache urteilt auch auf einer lauten Maschine. Diese
# Richtung prueft tests/lastwache_abdeckung_2666_test.sh schon in beide
# Richtungen; hier bleibt sie als Kurzschluss, damit dieser Waechter allein
# aussagekraeftig ist.
ohne=""
while IFS= read -r t; do
  case "$t" in ''|\#*) continue ;; esac
  f="tests/${t%% *}"
  [ -f "$f" ] || { ohne="$ohne ${t%% *}(fehlt)"; continue; }
  grep -q "lastwache.sh" "$f" || ohne="$ohne ${t%% *}"
done < "$MESS"
if [ -z "$ohne" ]; then
  ok "jede Messung bindet die Lastwache ein"
else
  bad "ohne Lastwache:$ohne"
fi

# ── 4) In liste-seriell.txt gibt es den Grund `zeiturteil` nicht mehr
#
# Er war der Grund, mit dem die Messungen dort standen. Bleibt er stehen,
# kommt die naechste Messung auf demselben Weg wieder herein.
if grep -qE "^[^#].*[[:space:]]zeiturteil([[:space:]]|$)" tests/liste-seriell.txt; then
  bad "tests/liste-seriell.txt traegt wieder einen Eintrag mit Grund 'zeiturteil'"
else
  ok "tests/liste-seriell.txt traegt keinen Eintrag mehr mit Grund 'zeiturteil'"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: jedes Zeiturteil faellt an genau einer Stelle (#2779)"
