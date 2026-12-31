#!/usr/bin/env bash
# tests/properties_skalierung_4140_test.sh -- #4140: die Property-Suche lief je
# Zugriff ueber die Eintraege ALLER Klassen. 8-mal so viele Klassen duerfen
# deshalb hoechstens 16-mal so viel kosten (linear: 8, vorher: 48).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

gen() { # klassen -> Quelle mit 20 Properties und 100 Zugriffen je Klasse
  awk -v C="$1" 'BEGIN {
    for (c = 0; c < C; c++) {
      print "type T" c " = class {"
      for (f = 0; f < 20; f++) printf "  FX%d: int64;\n  property X%d: int64 read FX%d write FX%d;\n", f, f, f, f
      print "  fn Use(): int64 {\n    var s: int64 := 0;"
      for (u = 0; u < 50; u++) printf "    self.X%d := %d; s := s + self.X%d;\n", u % 20, u, (u + 1) % 20
      print "    return s;\n  }\n};"
    }
    print "fn main(): int64 {\n  var s: int64 := 0;"
    for (c = 0; c < C; c++) printf "  var o%d: T%d := new T%d(); s := s + o%d.Use();\n", c, c, c, c
    print "  return 0;\n}"
  }'
}

# Instruktionen, ohne perf die User-CPU-Zeit in ms (bei Verhaeltnis 8 gegen 48 genuegt das).
mass=ms
grep -q '^[0-9]' <<<"$(perf stat -x, -e instructions:u true 2>&1)" && mass=instr
kosten() { # quelle
  local TIMEFORMAT=%3U wert
  if [ "$mass" = instr ]; then
    perf stat -x, -o "$TMP/perf" -e instructions:u "$LYXC" --std-path="$ROOT" -O0 --no-lint "$1" -o "$TMP/bin" >"$TMP/log" 2>&1 || return 1
    wert="$(grep instructions "$TMP/perf" | cut -d, -f1)"
  else
    { time "$LYXC" --std-path="$ROOT" -O0 --no-lint "$1" -o "$TMP/bin" >"$TMP/log" 2>&1 || return 1; } 2>"$TMP/zeit"
    wert="$(tr -d '.,' <"$TMP/zeit")"; wert=$((10#$wert))
  fi
  echo "$wert"
}

gen 50 >"$TMP/k50.lyx"; gen 400 >"$TMP/k400.lyx"
a="$(kosten "$TMP/k50.lyx")" && b="$(kosten "$TMP/k400.lyx")" || { echo "FAIL uebersetzen"; grep -m3 -i error "$TMP/log"; exit 1; }
[ -x "$TMP/bin" ] && "$TMP/bin" || { echo "FAIL Erzeugnis laeuft nicht"; exit 1; }
if [ "$b" -le $((a * 16)) ]; then
  echo "properties_skalierung_4140: PASS ($mass 50=$a 400=$b)"
else
  echo "FAIL properties_skalierung_4140: $mass 50=$a 400=$b (mehr als das 16-fache)"; exit 1
fi
