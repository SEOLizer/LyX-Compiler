#!/usr/bin/env bash
# tests/rt_regler_live_3014_test.sh -- Regler im Betrieb: Affinitaetsschrumpf und Speicherdruck (#3014).
#
# affin:    Pool mit 8 Arbeitern, Regler an. Nach 1 s verkleinert taskset -a -p die Menge der
#           Prozessthreads auf CPU 0-3. Erwartet: kein Absturz (rc 0), Aufgaben laufen weiter,
#           Arbeiterzahl am Ende <= 4 (der Regler kappt auf die Affinitaet).
# speicher: fake cgroup memory.max = 256 MB (Test-Naht, gleicher Baum wie cgroup v2), 220 MB
#           angefasst: RSS >= 80 % des Budgets. Erwartet: Budgetstufe >= 1 und die wirksame
#           Blockgroesse kleiner als die Basis beim Start (sonst hat der Regler nicht reagiert).
# Nur Lastabhaengigkeit der Fristen: der Affinitaetsfall braucht 8 CPUs (sonst UEBERSPRUNGEN).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_regler_live_3014_probe.lyx" -o "$TMP/p" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "uebersetzt"
wert() { printf '%s\n' "$1" | sed -n "s/^$2=//p" | head -1; }

# affin
if [ "$(nproc)" -ge 8 ]; then
  "$TMP/p" affin > "$TMP/aff.txt" 2>&1 &
  PID=$!
  sleep 1
  taskset -a -p -c 0-3 "$PID" > /dev/null 2>&1 || true
  wait "$PID"; RC=$?
  AUS="$(cat "$TMP/aff.txt")"
  AK="$(wert "$AUS" aktiv)"; AU="$(wert "$AUS" aufgaben)"
  if [ "$RC" -eq 0 ] && [ -n "$AU" ] && [ "$AU" -gt 0 ]; then ok "Affinitaet 8 -> 0-3 im Lauf: rc 0, $AU Aufgaben ohne Absturz"
  else nok "Affinitaetsschrumpf: rc=$RC aufgaben='$AU'"; fi
  if [ -n "$AK" ] && [ "$AK" -ge 1 ] && [ "$AK" -le 4 ]; then ok "Arbeiter am Ende $AK, <= 4 erlaubte CPUs"
  else nok "Arbeiter am Ende '$AK', erwartet 1..4"; fi
else
  echo "UEBERSPRUNGEN Affinitaetsschrumpf: $(nproc) CPUs, Fall braucht 8 (Menge 0-3 muss echte Verkleinerung sein)"
fi

# speicher
W="$TMP/cg"; mkdir -p "$W/lyx/mem"
printf '268435456\n' > "$W/lyx/mem/memory.max"
printf '0::/lyx/mem\n' > "$TMP/proc"
AUS="$("$TMP/p" speicher "$W" "$TMP/proc" 2>&1)"; RC=$?
ST="$(wert "$AUS" stufe)"; CH="$(wert "$AUS" chunk)"; BA="$(wert "$AUS" basis)"
if [ "$RC" -eq 0 ] && [ -n "$ST" ] && [ "$ST" -ge 1 ]; then ok "Speicherdruck (220 MB von 256 MB): Budgetstufe $ST"
else nok "Speicherdruck: rc=$RC stufe='$ST'"; fi
if [ -n "$CH" ] && [ -n "$BA" ] && [ "$CH" -lt "$BA" ]; then ok "Blockgroesse $CH < Basis $BA (Allokator kleiner geworden)"
else nok "Blockgroesse '$CH' nicht kleiner als Basis '$BA'"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
