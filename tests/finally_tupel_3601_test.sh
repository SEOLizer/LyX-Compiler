#!/usr/bin/env bash
# tests/finally_tupel_3601_test.sh — #3601: Tupelrueckgabe in try mit finally (x86-64).
#
# Der finally-Rumpf ruft Funktionen. Das zweite Element der Tupelrueckgabe lebt
# in rdx; der Unwind ueber den try-Block sicherte nur rax, also kam hinter dem
# finally der Wert 1 statt 9. Misst den WERT der Rueckgabe, nicht das Bauen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

if ! "$LYXC" --std-path="$ROOT" "$ROOT/tests/finally_tupel_3601.lyx" -o "$TMP/b" >"$TMP/log" 2>&1; then
  echo "FAIL #3601: uebersetzt nicht ($(grep -m1 -i error "$TMP/log"))"; exit 1
fi
ist="$(timeout 20 "$TMP/b" 2>&1)"
soll="$(cat "$ROOT/tests/finally_tupel_3601.expected")"
if [ "$ist" = "$soll" ]; then
  echo "PASS #3601 Tupelrueckgabe in try/finally: $soll"; echo "--- 1 PASS, 0 FAIL"
else
  echo "FAIL #3601: [$ist] statt [$soll]"; echo "--- 0 PASS, 1 FAIL"; exit 1
fi
