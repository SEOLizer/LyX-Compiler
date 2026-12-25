#!/usr/bin/env bash
# tests/poke_array_warnung_4045_test.sh -- #4045: poke*(@a) auf eine Array-Variable trifft den
# Verweis im Slot. Es bleibt gueltig (Entscheidung), wird aber gemeldet; @skalar und @a[0]
# bleiben still und wirken.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
bau() { "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.log" 2>&1; }
# Array: Modulvariable, Local und Parameter -- drei Meldungen, Programm uebersetzt.
cat > "$TMP/a.lyx" <<'L'
pub var B: int64[4];
fn p(q: int64[4]) { poke64(@q, 1); }
fn main(): int64 {
  var l: int64[4];
  if (0 == 1) { poke64(@B, 42); poke32(@l, 1); p(B); }
  return 0;
}
L
if bau a; then ok array-uebersetzt; else no array-uebersetzt "$(grep -i -m3 error "$TMP/a.log")"; fi
n=$(grep -c "#4045" "$TMP/a.log"); [ "$n" = 3 ] && ok array-drei-meldungen || no array-meldungen "$n: $(grep -i hinweis "$TMP/a.log")"
# Gegenseite: Skalar und Element bleiben still, der Wert kommt an.
cat > "$TMP/s.lyx" <<'L'
pub var S: int64 := 0;
pub var B: int64[4];
fn main(): int64 {
  var v: int64 := 0;
  poke64(@v, 40); poke64(@S, 1); poke64(@B[0], 1);
  return v + S + B[0];
}
L
if bau s && ! grep -q "#4045" "$TMP/s.log"; then ok skalar-still; else no skalar-still "$(grep -i -m3 '4045\|error' "$TMP/s.log")"; fi
"$TMP/s"; rc=$?; [ $rc = 42 ] && ok skalar-wirkung || no skalar-wirkung "rc=$rc"
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
