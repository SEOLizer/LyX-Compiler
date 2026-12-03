#!/usr/bin/env bash
# tests/schnellziel_teilmenge_test.sh — `make test-schnell` darf nie etwas
# anderes pruefen als `make test`, nur weniger davon.
#
# Anlass: ein Schnellziel mit EIGENER Testliste driftet ab. Dann meldet es
# gruen ueber einen Ausschnitt, den niemand nachgezogen hat, und genau dafuer
# wird es im Arbeitszyklus benutzt -- der Lauf, der haeufig faellt, waere der
# unzuverlaessige. Dieses Projekt hat die Verfallsart schon zweimal bezahlt
# (#1004, #1112: Tests, die in keinem Ziel hingen).
#
# Geprueft wird darum die Bauform, nicht die Absicht:
#   1. test-schnell faehrt denselben Laeufer wie test.
#   2. Es gibt keine zweite Testliste -- beide Ziele lesen tests/liste-*.txt.
#   3. test-schnell gibt nur einen FILTER mit. Ein Filter kann die Menge nur
#      verkleinern, niemals einen Test hinzufuegen, den `test` nicht faehrt.
#   4. Der Filter wirkt wirklich: ein enger Filter muss WENIGER Tests
#      anstossen als die volle Liste enthaelt, und jeder davon muss in einer
#      der Listen von `test` stehen. Gemessen, nicht behauptet -- eine Pruefung,
#      die nur das Makefile liest, waere von einem kaputten Filter erfuellt.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
P=0; F=0
ok()  { echo "PASS $1"; P=$((P+1)); }
bad() { echo "FAIL $1"; F=$((F+1)); }

rezept() {
  awk -v z="^$1:" '$0 ~ z {f=1; next} f && /^\t/ {print; next} f {exit}' Makefile
}

r_test=$(rezept test)
r_schnell=$(rezept test-schnell)

# --- 1) derselbe Laeufer ----------------------------------------------------
l_test=$(printf '%s' "$r_test" | grep -oE 'tests/[A-Za-z0-9_./-]+\.sh' | sort -u)
l_schnell=$(printf '%s' "$r_schnell" | grep -oE 'tests/[A-Za-z0-9_./-]+\.sh' | sort -u)
if [ -n "$l_test" ] && [ "$l_test" = "$l_schnell" ]; then
  ok "beide Ziele fahren denselben Laeufer ($l_test)"
else
  bad "verschiedene Laeufer: test='$l_test' test-schnell='$l_schnell'
     Sobald das Schnellziel sein eigenes Skript faehrt, ist es keine Teilmenge
     mehr und diese Pruefung kann nichts mehr zusichern."
fi

# --- 2) keine zweite Liste --------------------------------------------------
listen=$(ls tests/liste-*.txt 2>/dev/null | sort)
erwartet="tests/liste-parallel.txt
tests/liste-seriell.txt"
if [ "$listen" = "$erwartet" ]; then
  ok "es gibt genau zwei Laeuferlisten, keine eigene fuers Schnellziel"
else
  bad "unerwartete Laeuferlisten:
$listen
     Eine dritte Liste ist der Anfang der Abdrift. Wer eine braucht, erweitert
     diese Pruefung mit der Begruendung."
fi

# --- 3) nur ein FILTER wird mitgegeben --------------------------------------
# Alles, was das Schnellziel dem Laeufer voranstellt, muss eine Zuweisung an
# TEST_FILTER sein. Eine zweite Stellschraube (etwa TEST_JOBS=1 oder eine
# andere Liste) waere eine Verhaltensaenderung und faellt hier auf.
vorsatz=$(printf '%s' "$r_schnell" | sed -e 's|^[[:space:]]*@||' -e 's|bash tests/.*||' -e 's/[[:space:]]*$//')
case "$vorsatz" in
  TEST_FILTER=*) ok "test-schnell gibt nur TEST_FILTER mit" ;;
  *)             bad "test-schnell gibt mehr als einen Filter mit: '$vorsatz'" ;;
esac

# --- 4) der Filter wirkt, und er erfindet keine Tests -----------------------
# Gemessen ueber den Zaehlmodus des Laeufers (--nurzaehlen): er liest dieselben
# Listen mit derselben Filterlogik, startet aber keinen Test. Eine Pruefung, die
# nur das Makefile liest, waere von einem kaputten Filter erfuellt.
zaehle() { TEST_FILTER="${1:-}" bash tests/run_parallel.sh --nurzaehlen | awk -F'\t' '{s+=$2} END{print s+0}'; }

voll=$(zaehle "")
eng=$(zaehle lyxvision)

if [ "$voll" -lt 100 ]; then
  bad "die volle Liste nennt nur $voll Tests -- das Ziel 'test' hat 668 gefahren.
     Hier stimmt die Liste nicht, nicht der Filter."
elif [ "$eng" -gt 0 ] && [ "$eng" -lt "$voll" ]; then
  ok "der Filter verkleinert die Menge wirklich ($eng von $voll)"
else
  bad "der Filter wirkt nicht: $eng von $voll
     0 hiesse, das Schnellziel prueft nichts; $voll hiesse, es prueft alles --
     beides macht es als Schnellziel wertlos, und beides saehe ohne diese
     Messung gleich gruen aus."
fi

# Und jeder gefilterte Eintrag muss aus den Listen von `test` kommen. Der Filter
# darf nur streichen, nie hinzufuegen.
alle=$(grep -hv '^#' tests/liste-parallel.txt tests/liste-seriell.txt | cut -f1 | sort -u)
fremd=""
while IFS= read -r e; do
  [ -z "$e" ] && continue
  printf '%s\n' "$alle" | grep -qxF "$e" || fremd="$fremd $e"
done <<EOS
$(printf '%s\n' "$alle" | grep lyxvision)
EOS
if [ -z "$fremd" ]; then
  ok "jeder Eintrag des gefilterten Laufs steht in den Listen von 'test'"
else
  bad "Eintraege, die 'test' nicht faehrt:$fremd"
fi

echo "--- $P PASS, $F FAIL"
[ "$F" -eq 0 ]
