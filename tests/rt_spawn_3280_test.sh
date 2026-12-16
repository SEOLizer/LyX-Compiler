#!/usr/bin/env bash
# tests/rt_spawn_3280_test.sh -- RtSpawn auf nicht gestartetem Pool (#3280).
#
# Vor dem Fix: RtSpawn gab 0 zurueck, RtJoin(0) stuerzte ab (rc 139 unter
# taskset -c 0,1,4,5). Nachweis am WERT: jede der 100 Aufgaben laeuft genau
# einmal (Zelle == 100), und der Pool hat selbst gestartet (Arbeiter > 0).
# Geprueft auf dem Host und unter der Vier-CPU-Maske aus dem CI-Bericht.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_spawn_3280_probe.lyx" -o "$TMP/p" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "uebersetzt"

pruefe() { # $1 Name, Rest: Befehl
  local name="$1"; shift
  local aus rc
  aus="$(timeout 60 "$@" 2>&1)"; rc=$?
  if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$aus" | sed -n 's/^zelle=//p')" = "100" ] \
     && [ "$(printf '%s\n' "$aus" | sed -n 's/^arbeiter=//p')" -gt 0 ]; then
    ok "$name: 100 Aufgaben je genau einmal, Pool selbst gestartet ($(printf '%s\n' "$aus" | sed -n 's/^arbeiter=/Arbeiter /p'))"
  else
    nok "$name: rc=$rc, $(printf '%s\n' "$aus" | tr '\n' ' ' | cut -c1-160)"
  fi
}

pruefe "Host" "$TMP/p"
if [ "$(nproc)" -ge 6 ]; then
  pruefe "taskset -c 0,1,4,5" taskset -c 0,1,4,5 "$TMP/p"
else
  echo "UEBERSPRUNGEN taskset -c 0,1,4,5: Maschine hat weniger als 6 CPUs"
fi
pruefe "taskset -c 0" taskset -c 0 "$TMP/p"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
