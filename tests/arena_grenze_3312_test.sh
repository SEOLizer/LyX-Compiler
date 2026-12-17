#!/usr/bin/env bash
# tests/arena_grenze_3312_test.sh — #3312: die Arena (src/std/alloc.lyx) meldet
# eine fehlgeschlagene Chunk-Anforderung, statt still 0 zurueckzugeben.
#
# Messung (Wirkung, kein Vorhandensein): ein Programm fordert ueber die Arena
# einmal klein (4096 B) und einmal gross (600 MB) an, unter ulimit -v 512 MB.
# Der kleine Chunk (256 MB) passt, der grosse (600 MB + Puffer) nicht.
#   - grosse Anforderung: stderr nennt die Groesse, Rueckgabe 0, rc 0
#   - kleine Anforderung: kein Meldungstext, Zeiger != 0
# Vor dem Fix war die grosse Anforderung still (keine Meldung), der Test rot.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/gross.lyx" <<'LYX'
import src.std.alloc as ar;

fn main(): int64 {
  var p: int64 := ar.alloc(629145600);
  PrintLn(p);
  return 0;
}
LYX
cat > "$TMP/klein.lyx" <<'LYX'
import src.std.alloc as ar;

fn main(): int64 {
  var p: int64 := ar.alloc(4096);
  PrintLn(p != 0);
  return 0;
}
LYX

if ! "$LYXC" --std-path="$ROOT" "$TMP/gross.lyx" -o "$TMP/gross" >"$TMP/c1.log" 2>&1 ||
   ! "$LYXC" --std-path="$ROOT" "$TMP/klein.lyx" -o "$TMP/klein" >"$TMP/c2.log" 2>&1; then
  nok "Probeprogramme uebersetzen sich nicht (siehe $TMP/c*.log)"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi

# Grosse Anforderung: Meldung mit Groesse, Rueckgabe 0.
out="$( (ulimit -v 524288; "$TMP/gross" 2>"$TMP/gross.err") )"; rc=$?
if [ "$rc" -eq 0 ] && [ "$out" = "0" ] && grep -q "Arena-Chunk nicht zu bekommen, Anforderung 629145600 Byte abgelehnt" "$TMP/gross.err"; then
  ok "grosse Anforderung meldet Groesse und gibt 0 zurueck"
else
  nok "grosse Anforderung still oder falsch (rc=$rc out=$out err=$(cat "$TMP/gross.err"))"
fi

# Kleine Anforderung: keine Meldung, Zeiger gueltig.
out="$( (ulimit -v 524288; "$TMP/klein" 2>"$TMP/klein.err") )"; rc=$?
if [ "$rc" -eq 0 ] && [ "$out" = "true" ] && [ ! -s "$TMP/klein.err" ]; then
  ok "kleine Anforderung ohne Meldung, Zeiger != 0"
else
  nok "kleine Anforderung (rc=$rc out=$out err=$(cat "$TMP/klein.err"))"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
