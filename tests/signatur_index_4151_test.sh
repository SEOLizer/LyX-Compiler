#!/usr/bin/env bash
# tests/signatur_index_4151_test.sh -- #4151 Schritt 2: die Signaturtabelle wurde
# je Aufruf linear durchsucht. Was 3000 Aufrufe kosten, darf deshalb nicht von der
# Zahl der uebrigen importierten Funktionen abhaengen (vorher 6,7-fach, jetzt 1,15).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

gen() { # funktionen aufrufe -> $TMP/u.lyx, $TMP/m.lyx
  awk -v N="$1" 'BEGIN { print "unit u;"
    for (i = 0; i < N; i++) printf "pub fn g%d(a: array<int64>, b: array<int64>, c: array<int64>, d: array<int64>, e: array<int64>, f: array<int64>): int64 { return %d; }\n", i, i }' >"$TMP/u.lyx"
  awk -v M="$2" 'BEGIN { print "import u;\nfn main(): int64 {\n  var a: array<int64> := [1];\n  var s: int64 := 0;"
    for (i = 0; i < M; i++) print "  s := s + g0(a, a, a, a, a, a);"
    print "  return 0;\n}" }' >"$TMP/m.lyx"
}

# Instruktionen, ohne perf die User-CPU-Zeit in ms.
mass=ms
grep -q '^[0-9]' <<<"$(perf stat -x, -e instructions:u true 2>&1)" && mass=instr
kosten() { # funktionen aufrufe
  local TIMEFORMAT=%3U wert
  gen "$1" "$2"
  if [ "$mass" = instr ]; then
    (cd "$TMP" && perf stat -x, -o perf -e instructions:u "$LYXC" --std-path="$ROOT" -O0 --no-lint m.lyx -o bin >log 2>&1) || return 1
    wert="$(grep instructions "$TMP/perf" | cut -d, -f1)"
  else
    { time (cd "$TMP" && "$LYXC" --std-path="$ROOT" -O0 --no-lint m.lyx -o bin >log 2>&1) || return 1; } 2>"$TMP/zeit"
    wert="$(tr -d '.,' <"$TMP/zeit")"; wert=$((10#$wert))
  fi
  echo "$wert"
}

a="$(kosten 10 1)" && b="$(kosten 10 3000)" && c="$(kosten 600 1)" && d="$(kosten 600 3000)" \
  || { echo "FAIL uebersetzen"; grep -m3 -i error "$TMP/log"; exit 1; }
[ -x "$TMP/bin" ] && "$TMP/bin" || { echo "FAIL Erzeugnis laeuft nicht"; exit 1; }
klein=$((b - a)); gross=$((d - c))
if [ "$gross" -le $((klein * 4)) ]; then
  echo "signatur_index_4151: PASS ($mass je 3000 Aufrufe: 10 Fn=$klein, 600 Fn=$gross)"
else
  echo "FAIL signatur_index_4151: $mass je 3000 Aufrufe: 10 Fn=$klein, 600 Fn=$gross (mehr als das Vierfache)"; exit 1
fi
