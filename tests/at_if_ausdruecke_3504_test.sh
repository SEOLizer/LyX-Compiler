#!/usr/bin/env bash
# tests/at_if_ausdruecke_3504_test.sh — #3504: der Mutationslauf zeigte, dass kein
# Test den @if-Auswerter (sema._evalConstExpr) misst. Je Operator eine wahre
# Bedingung und ihre Verneinung; gemessen wird, welcher Zweig im Programm steht.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
T="${TMPDIR:-/tmp}/atif3504.$$"; mkdir -p "$T"; trap 'rm -rf "$T"' EXIT
SOLL="1+ 1. 2+ 2. 3+ 3. 4+ 4. 5+ 5. 6+ 6. 7+ 7. 8+ 8. 9+ 9. 10+ 10. 11+ 11. 12+ 12. 13+ 13. 14+ 14. 15+ 15. 16+ 16. 17+ 17. 18+ 18. 19+ 19. 20+ 20. 21+ 21. 22+ 22. 23+ 23. 24+ 24. y"
( ulimit -v 8000000; "$LYXC" --std-path="$ROOT" "$ROOT/tests/mutation_korpus/at_if.lyx" -o "$T/p" ) >"$T/log" 2>&1 \
  || { echo "FAIL at_if_uebersetzt: $(tail -3 "$T/log")"; exit 1; }
ist="$("$T/p" | sed 's/ *$//')"
if [ "$ist" = "$SOLL" ]; then echo "PASS at_if_zweige"; else echo "FAIL at_if_zweige: $ist"; exit 1; fi
