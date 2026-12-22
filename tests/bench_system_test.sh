#!/usr/bin/env bash
# tests/bench_system_test.sh — Selbsttests des Benchmark-Systems (python3 -m bench).
#
#   1. Statistik, Orakel, Ergebnispruefung, Integritaet: bench/test_bench.py
#      (ohne Compiler; Mindesttests aus dem Konzept, Abschnitt 11).
#   2. Ende-zu-Ende: ein A/A-Quicklauf mit dem lokalen lyxc. Gemessen wird
#      WIRKUNG, nicht Zeit: Lauf gueltig, 6 Paare, Integritaet gruen,
#      Offline-Auswertung identisch zur Laufauswertung, und eine
#      manipulierte Rohdatenzeile macht `report` rot.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$ROOT" || exit 1

if out=$(python3 -m unittest bench.test_bench 2>&1); then ok "unit: Statistik/Orakel/Pruefung/Integritaet"
else no "unit" "$(echo "$out" | tail -8)"; fi

if [ ! -x "$LYXC" ]; then no "Ende-zu-Ende" "kein lyxc ($LYXC)"
else
  ( ulimit -v 4000000; python3 -m bench run --lyxc "$LYXC" --base "$LYXC" --seed 1 --out "$TMP/r" >"$TMP/run.log" 2>&1 ); rc=$?
  [ $rc -eq 0 ] && ok "A/A-Quicklauf rc 0" || no "A/A-Quicklauf" "rc=$rc $(tail -3 "$TMP/run.log")"
  n=$(grep -c '"phase": "measure"' "$TMP/r/samples.jsonl" 2>/dev/null)
  [ "$n" = 12 ] && ok "12 Messproben (6 Paare)" || no "Probenzahl" "$n"
  python3 -m bench report "$TMP/r" >"$TMP/rep1.json" 2>&1 && ok "report prueft Integritaet" || no "report" "$(cat "$TMP/rep1.json")"
  python3 - "$TMP/r" "$TMP/rep1.json" <<'P' && ok "Offline-Auswertung == Laufauswertung" || no "Offline" "weicht ab"
import json,sys
a=json.load(open(sys.argv[1]+"/summary.json")); b=json.load(open(sys.argv[2]))
sys.exit(0 if a==b else 1)
P
  sed -i '1s/"raw_ns": [0-9]*/"raw_ns": 1/' "$TMP/r/samples.jsonl"
  python3 -m bench report "$TMP/r" >/dev/null 2>&1 && no "Manipulation" "nicht erkannt" || ok "manipulierte Rohdatenzeile erkannt"
fi
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
