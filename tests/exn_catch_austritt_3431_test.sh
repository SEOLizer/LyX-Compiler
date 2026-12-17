#!/usr/bin/env bash
# tests/exn_catch_austritt_3431_test.sh — #3431 (2), x86_64: ein `throw` im catch-Rumpf
# laeuft das finally SEINER Ebene nicht mehr aus, obwohl deren Handler dort schon
# zurueckgesetzt ist. Gemessen wird die WIRKUNG: der Zaehler im finally.
# Vorher: fin=1 statt 11 (der innere finally-Lauf nach dem throw in der catch
# fehlte). Gegenseite: throw im try-Rumpf (Handler steht) laeuft das finally einmal,
# return/break im catch-Rumpf bleiben richtig.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/a.lyx" <<'EOF2'
var fin: int64 := 0;
var outer: int64 := 0;
fn g(i: int64): int64 {
  try {
    try { throw i; } catch (e) { return 11; } finally { fin := fin + 1; }
  } catch (e2) { outer := outer + 1; return 12; }
  return 13;
}
fn h(i: int64): int64 {
  try {
    try { throw i; } catch (e) { throw 42; } finally { fin := fin + 10; }
  } catch (e2) { outer := outer + 100; return e2 + 1; }
  return 13;
}
fn s(i: int64): int64 {
  var r: int64 := 0;
  for k := 0 to 3 {
    try { throw k; } catch (e) { if (k == 1) { break; } r := r + 1; }
  }
  return r;
}
fn main(): int64 {
  PrintLn(StrFromInt(g(3)));
  PrintLn(StrFromInt(h(3)));
  PrintLn(StrFromInt(s(3)));
  PrintLn(StrFromInt(fin));
  PrintLn(StrFromInt(outer));
  return 0;
}
EOF2
# g: 11 (inner finally +1), h: 43 (inner finally +10 auf dem Wurfweg), s: 1, fin: 11, outer: 100
SOLL="11|43|1|11|100|"
if ( cd "$TMP" && timeout 240 "$LYXC" --std-path="$ROOT" a.lyx -o "$TMP/a" ) >"$TMP/a.log" 2>&1; then
  aus="$( ( ulimit -v 8000000; "$TMP/a" ) 2>&1 | tr '\n' '|')"
  if [ "$aus" = "$SOLL" ]; then ok "throw im catch-Rumpf laeuft das eigene finally: [$aus]"
  else nok "[$aus] statt [$SOLL]"; fi
else nok "uebersetzt nicht: $(head -c 200 "$TMP/a.log")"; fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
