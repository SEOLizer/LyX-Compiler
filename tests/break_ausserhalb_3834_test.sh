#!/usr/bin/env bash
# tests/break_ausserhalb_3834_test.sh -- #3834: `break`/`continue` ausserhalb jeder
# Schleife (bzw. switch/match fuer break) ist ein Uebersetzungsfehler. Vorher
# uebersetzte `{ break; }` und lief in SIGSEGV. Beide Seiten: erlaubte Stellen
# (Schleife, switch, match, verschachtelt) muessen weiter laufen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
abgewiesen() {  # $1 Name, $2 Quelltext
  printf '%s\n' "$2" > "$TMP/$1.lyx"
  "$LYXC" "$TMP/$1.lyx" -o "$TMP/$1" >/dev/null 2>"$TMP/$1.err"; local rc=$?
  if [ $rc -ne 0 ] && grep -q "#3834" "$TMP/$1.err" && [ ! -x "$TMP/$1" ]; then echo "PASS $1 abgewiesen"; else echo "FAIL $1: rc=$rc"; FAIL=1; fi
}
abgewiesen blk_break   'fn main(): int64 { { break; } PrintInt(1); return 0; }'
abgewiesen fn_break    'fn main(): int64 { if 1 == 1 { break; } return 0; }'
abgewiesen blk_cont    'fn main(): int64 { { continue; } return 0; }'
abgewiesen lam_break   'fn main(): int64 { var i: int64 := 0; while i < 2 { var f: fn(): int64 := fn(): int64 { break; return 0; }; i := i + 1; } return 0; }'
# Erlaubte Stellen: Ergebnis messen.
cat > "$TMP/ok.lyx" <<'LYX'
fn main(): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while true {
    i := i + 1;
    if i == 2 { continue; }
    switch (i) { case 4: { s := s + 100; break; } default: { s := s + i; break; } }
    if i > 5 { break; }
  }
  for k in 0..3 { if k == 1 { continue; } s := s + 1000; }
  // Sammlungsschleifen (#3172) sind umgeschrieben und zaehlen als Schleife:
  var fest: int64[3] := [1, 2, 3];
  for x in fest do { if (x == 1) { continue; } if (x == 2) { break; } s := s + 50000; }
  var m: Map<int64, int64>;
  m[7] := 1;
  for kk, vv in m { if (kk == 7) { continue; } break; }
  PrintInt(s);
  return 0;
}
LYX
"$LYXC" "$TMP/ok.lyx" -o "$TMP/ok" >/dev/null 2>&1 || { echo "FAIL ok: uebersetzt nicht"; FAIL=1; }
got="$("$TMP/ok" 2>&1)"
# i=1:+1, i=2 skip, i=3:+3, i=4:+100, i=5:+5, i=6:+6 -> 115; Schleife 0..3 (inklusive): 3*1000
if [ "$got" = "3115" ]; then echo "PASS erlaubte Stellen"; else echo "FAIL erlaubte Stellen: '$got' (erwartet 3115)"; FAIL=1; fi
exit $FAIL
