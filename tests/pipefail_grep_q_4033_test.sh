#!/usr/bin/env bash
# #4033: unter `pipefail` ist `erzeuger | grep -q` ein Wackelurteil -- grep
# endet beim ersten Treffer, der Erzeuger stirbt an SIGPIPE (141), und aus einem
# Treffer wird "nicht gefunden" (negiert: falsches PASS).
# Abhilfe: `grep >/dev/null -c` liest die Eingabe zu Ende.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/lyxc_guard.sh"
cd "$ROOT" || exit 1
P=0; F=0
ok()  { echo "PASS $1"; P=$((P+1)); }
bad() { echo "FAIL $1"; F=$((F+1)); }

# Die Ursache selbst, beide Seiten.
viel() { echo treffer; seq 200000; }
( set -o pipefail; viel 2>/dev/null | grep -q treffer ) && bad "grep -q: erwartet 141, war 0" || ok "grep -q bricht die Pipe (Treffer gilt als Fehlschlag)"
( set -o pipefail; viel | grep >/dev/null -c treffer ) && ok "grep -c meldet den Treffer" || bad "grep -c"
( set -o pipefail; viel | grep >/dev/null -c fehlt ) && bad "grep -c ohne Treffer war 0" || ok "grep -c ohne Treffer: rc != 0"

# Waechter ueber den Bestand.
funde="$(grep -lE '^[[:space:]]*set[[:space:]][^#]*pipefail' tests/*.sh tests/*/*.sh tools/*.sh \
  | grep -v pipefail_grep_q_4033 \
  | xargs grep -nE '(^|[^|])\|[[:space:]]*(LC_ALL=[^ ]+ +)?[ef]?grep([[:space:]]+-[A-Za-z]+)*[[:space:]]+(-[A-Za-z]*q[A-Za-z]*|--quiet)([[:space:]]|$)')"
if [ -z "$funde" ]; then ok "kein '| grep -q' in Skripten mit pipefail"
else bad "'| grep -q' unter pipefail:"; printf '%s\n' "$funde" | head -20; fi

echo "--- $P PASS, $F FAIL"
[ "$F" = 0 ]
