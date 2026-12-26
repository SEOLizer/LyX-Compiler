#!/usr/bin/env bash
# tests/num_schranken_3656_test.sh — #3656: Intervallschranken zur Laufzeit,
# Einschluss gegen std/rat, Grenzfaelle. Der exakte Resttest wird ueber degrees
# in num_adaptive_3657_test.sh gemessen.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
for o in --no-opt -O1 -O3; do
  if ! "$LYXC" "$ROOT/tests/num_schranken_3656.lyx" --std-path="$ROOT" -o "$TMP/s" $o > "$TMP/log" 2>&1; then
    cat "$TMP/log"; echo "FAIL Uebersetzung $o"; exit 1
  fi
  out="$(ulimit -v 4000000; timeout 60 "$TMP/s")"
  if [ "$out" = "einschluesse 80 fehler 0" ]; then echo "PASS $o"; else echo "FAIL $o: $out"; FAIL=1; fi
done
[ "$FAIL" -eq 0 ]
