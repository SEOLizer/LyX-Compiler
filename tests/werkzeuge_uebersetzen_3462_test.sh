#!/usr/bin/env bash
# #3462: jedes Werkzeug, das tools/build_dist.sh aus diesem Baum baut, muss
# uebersetzen. Der Paketbau vermerkt ein Scheitern nur als ROT und bleibt gruen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
while IFS='|' read -r name quelle; do
  if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$quelle" -o "$TMP/$name") >"$TMP/log" 2>&1; then
    echo "PASS $name"; PASS=$((PASS+1))
  else
    echo "FAIL $name ($quelle): $(grep -i error "$TMP/log" | head -1)"; FAIL=$((FAIL+1))
  fi
done < <(sed -n 's/^ *"\([a-z]*\)|\$ROOT\/\(.*\.lyx\)"$/\1|\2/p' "$ROOT/tools/build_dist.sh")
# Leere Liste waere gruen, ohne etwas gemessen zu haben.
[ "$PASS$FAIL" != "00" ] || { echo "FAIL keine Werkzeuge in build_dist.sh gefunden"; FAIL=1; }
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
