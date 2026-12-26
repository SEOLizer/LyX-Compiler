#!/usr/bin/env bash
# tests/dec_plan_test.sh — #3692/#3693: affine Normalisierung und Gegenpruefung.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
if ! "$LYXC" "$ROOT/tests/dec_plan_test.lyx" --std-path="$ROOT" -o "$TMP/p" > "$TMP/bau.log" 2>&1; then
  grep -iE 'error' "$TMP/bau.log" | head; echo "FAIL Uebersetzung"; exit 1
fi
if out="$("$TMP/p")"; then echo "PASS Normalisierung und Gegenpruefung"; else echo "FAIL $out"; exit 1; fi
