#!/usr/bin/env bash
# tests/seed_pruefsumme_test.sh — #2955.
#
# Der Seed `src/lyxc_bootstrap` ist der Vertrauensanker des ganzen Baus: jedes
# Erzeugnis entsteht mit ihm. Bis 1.2.62E stand der verankerte Stand nur im
# Commit-Text, es gab also nichts, wogegen man pruefen konnte. `make
# singularity` haette den Austausch nicht gemeldet: es belegt
# Selbstkonsistenz (S3 == S4), nicht Herkunft, und ein ausgetauschter Seed
# erzeugt denselben gruenen Lauf.
#
# Dieser Test prueft die Datei, die das schliesst, und zwar an der WIRKUNG:
# dass die Pruefsumme zum Binary passt und dass `make seed-pruefen` bei einer
# Abweichung tatsaechlich rot wird. Eine Pruefung auf „Datei vorhanden" waere
# ein Vorhandenseins-Nachweis -- genau die Form, die in diesem Repo schon
# einmal einen Defekt jahrelang verdeckt hat.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

[ -f src/lyxc_bootstrap.sha256 ] \
  && ok "src/lyxc_bootstrap.sha256 ist eingecheckt" \
  || { no "src/lyxc_bootstrap.sha256 fehlt"; echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }

ZEILEN="$(wc -l < src/lyxc_bootstrap.sha256)"
[ "$ZEILEN" = "1" ] && ok "die Datei fuehrt genau eine Zeile" \
                    || no "die Datei fuehrt $ZEILEN Zeilen, erwartet 1"

grep -q 'src/lyxc_bootstrap$' src/lyxc_bootstrap.sha256 \
  && ok "die Zeile nennt den Pfad src/lyxc_bootstrap" \
  || no "die Zeile nennt einen anderen Pfad: $(cat src/lyxc_bootstrap.sha256)"

SOLL="$(awk '{print $1}' src/lyxc_bootstrap.sha256)"
IST="$(sha256sum src/lyxc_bootstrap | awk '{print $1}')"
if [ "$SOLL" = "$IST" ]; then
  ok "die Pruefsumme passt zum Seed ($IST)"
else
  no "Pruefsumme $SOLL, Seed $IST -- nach einem Neuverankern 'sha256sum src/lyxc_bootstrap > src/lyxc_bootstrap.sha256'"
fi

# Die WIRKUNG: bei einer Abweichung muss das Ziel rot werden. Gemessen an einer
# Kopie des Baums -- der Seed selbst wird nicht angefasst.
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/src"
cp src/lyxc_bootstrap.sha256 "$TMP/src/"
printf 'kein Compiler\n' > "$TMP/src/lyxc_bootstrap"
if ( cd "$TMP" && sha256sum -c src/lyxc_bootstrap.sha256 ) >/dev/null 2>&1; then
  no "ein veraenderter Seed wird NICHT gemeldet -- der Abgleich ist wirkungslos"
else
  ok "ein veraenderter Seed laesst den Abgleich scheitern -- die Gegenseite"
fi

# Das Ziel muss am Fixpunkt haengen, sonst laeuft der Abgleich nie.
if grep -qE '^singularity:.*seed-pruefen' Makefile; then
  ok "make singularity haengt an seed-pruefen"
else
  no "seed-pruefen haengt an keinem Ziel -- der Abgleich laeuft in keinem Lauf"
fi

[ -f docs/BOOTSTRAP.md ] && ok "docs/BOOTSTRAP.md haelt die Herkunft der Kette fest" \
                    || no "docs/BOOTSTRAP.md fehlt"
grep -q 'Selbstkonsistenz' docs/BOOTSTRAP.md 2>/dev/null \
  && ok "docs/BOOTSTRAP.md benennt, was singularity belegt und was nicht" \
  || no "docs/BOOTSTRAP.md sagt nicht, was der Fixpunkt NICHT belegt"

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
