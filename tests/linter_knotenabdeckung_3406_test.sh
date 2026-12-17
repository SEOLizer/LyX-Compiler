#!/usr/bin/env bash
# tests/linter_knotenabdeckung_3406_test.sh — #3406: Waechter fuer die
# Knotenabdeckung des Linters (src/frontend/linter.lyx).
#
# Der Linter kannte bis 1.3.6A 41 von 111 Knotenarten des Parsers; der Rest fiel
# im Default-Zweig still durch: der Rumpf wurde nie besucht, und eine nur dort
# gelesene Variable galt als "unused". Die WIRKUNG je Konstrukt misst
# tests/lint-golden/w001_knotenabdeckung.lyx (Teil von
# tests/linter_golden_3409_test.sh). Dieser Test haelt die LISTE zusammen,
# nach dem Muster von xt_opBehandelt: jede NK_* des Parsers steht im Linter in
# GENAU einer von drei Gruppen —
#   eigener Zweig    `con LNK_<name>` in linter.lyx
#   allgemeiner Abstieg   Zeile `// ABSTIEG NK_a NK_b ...` in der KNOTENABDECKUNG
#   Ausnahme         Zeile `// AUSNAHME NK_a ...: Grund` (Grund Pflicht)
# Eine neue NK_* ohne Eintrag macht den Test rot; ein Eintrag fuer eine NK_*,
# die es nicht gibt (Tippfehler, entfallene Art), ebenso. Die Gegenprobe
# am Waechter: er muss ueberhaupt etwas verglichen haben.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1
L="${LINTER_LYX:-src/frontend/linter.lyx}"   # Umgebung nur fuer die Gegenprobe

nk="$(grep -oE '^pub con NK_[A-Z_0-9]+' src/parser.lyx | sed 's/pub con //' | sort -u)"
lnk="$(grep -oE '^con LNK_[A-Z_0-9]+' $L | sed 's/con LNK_/NK_/' | sort -u)"
# Tabellenzeilen: `// ABSTIEG ...` und `// AUSNAHME ...` samt Fortsetzungszeilen
# (`//   NK_x NK_y: Grund`), bis zur naechsten Leerzeile bzw. Zeile ohne
# fuehrendes `//   `.
tab="$(awk '
  /^\/\/ (ABSTIEG|AUSNAHME) /   { grp=$2; sub(/^\/\/ [A-Z]+ /,""); print grp "\t" $0; next }
  /^\/\/   NK_/ && grp != ""    { print grp "\t" $0; next }
  { grp="" }' $L)"
abstieg="$(printf '%s\n' "$tab" | awk -F'\t' '$1=="ABSTIEG"{print $2}' | sed 's/:.*//' | grep -oE 'NK_[A-Z_0-9]+' | sort -u)"
ausnahme="$(printf '%s\n' "$tab" | awk -F'\t' '$1=="AUSNAHME"{print $2}' | sed 's/:.*//' | grep -oE 'NK_[A-Z_0-9]+' | sort -u)"

# Gegenprobe am Waechter
n_nk=$(printf '%s\n' "$nk" | wc -l); n_ab=$(printf '%s\n' "$abstieg" | grep -c .)
n_au=$(printf '%s\n' "$ausnahme" | grep -c .); n_l=$(printf '%s\n' "$lnk" | grep -c .)
if [ "$n_nk" -ge 100 ] && [ "$n_ab" -ge 10 ] && [ "$n_au" -ge 10 ] && [ "$n_l" -ge 30 ]; then
  ok "#3406 Waechter hat verglichen: $n_nk NK_*, $n_l eigene Zweige, $n_ab Abstieg, $n_au Ausnahmen"
else
  no "#3406 Waechter greift" "NK=$n_nk LNK=$n_l ABSTIEG=$n_ab AUSNAHME=$n_au -- Muster passt nicht mehr"
fi

# 1. jede NK_* ist untergebracht
fehl=""; for k in $nk; do
  c=0
  printf '%s\n' "$lnk" | grep -qx "$k" && c=$((c+1))
  printf '%s\n' "$abstieg" | grep -qx "$k" && c=$((c+1))
  printf '%s\n' "$ausnahme" | grep -qx "$k" && c=$((c+1))
  [ "$c" -ne 1 ] && fehl="$fehl $k($c)"
done
if [ -z "$fehl" ]; then ok "#3406 jede Knotenart steht in genau einer Gruppe"
else no "#3406 Zuordnung" "nicht in genau einer Gruppe (Anzahl in Klammern):$fehl"; fi

# 2. keine Tabelleneintraege ohne Gegenstueck im Parser
alt=""; for k in $abstieg $ausnahme; do printf '%s\n' "$nk" | grep -qx "$k" || alt="$alt $k"; done
if [ -z "$alt" ]; then ok "#3406 jeder Tabelleneintrag nennt eine echte NK_*"
else no "#3406 Tabelle" "kein NK_* im Parser:$alt"; fi

# 3. jede Ausnahme traegt einen Grund
blocks="$(awk '/^\/\/ AUSNAHME /{b++} END{print b+0}' $L)"
gruende="$(awk '/^\/\/ AUSNAHME /{in_b=1} in_b && /:/{g++; in_b=0} /^\/\/ [^A ]|^\/\/$|^\/\/ =/{in_b=0} END{print g+0}' $L)"
if [ "$blocks" -ge 1 ] && [ "$gruende" -ge "$blocks" ]; then ok "#3406 jede Ausnahme hat einen Grund ($blocks Gruppen)"
else no "#3406 Ausnahmegrund" "$blocks AUSNAHME-Gruppen, aber nur $gruende mit ':' Grund"; fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
