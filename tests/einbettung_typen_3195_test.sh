#!/usr/bin/env bash
# tests/einbettung_typen_3195_test.sh — Die Einbettung verliert keine Typwirkung: range, wraps,
# Kuerzung und uint64 verhalten sich wie beim echten Aufruf (#3195).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
baue() { rm -f "$TMP/c"; (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" "$@") >"$TMP/c.log" 2>&1; }
gleich() { # name, erwartet (Zeilen durch Leerzeichen); Quelle steht in $TMP/c.lyx
  baue || { no "$1" "compile: $(grep -i error "$TMP/c.log" | head -1)"; return; }
  got="$(timeout 5 "$TMP/c" 2>&1)"; rc=$?; got="$(echo "$got" | tr '\n' ' ')"
  if [ $rc -eq 0 ] && [ "$got" = "$2 " ]; then ok "$1"; else no "$1" "rc=$rc '$got' statt '$2'"; fi
}
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
type Kurs = int64 wraps 0..359;
fn f(a: int64): int64 { var k: Kurs := a; return k; }
fn g(a: int64): int64 { var k: int8 := a; return k; }
fn u(a: int64): int64 { var y: uint64 := a; return y >> 60; }
fn d(x: uint64): int64 { return x / 3; }
fn s(x: uint64): int64 { return x >> 60; }
fn p(x: uint8): int64 { return x; }
fn main(): int64 {
  var m: int64 := -1;
  PrintLn(f(370)); PrintLn(g(300)); PrintLn(u(m)); PrintLn(d(m)); PrintLn(s(m)); PrintLn(p(300));
  return 0;
}
EOF
gleich eingesetzt_wie_gerufen "10 44 15 6148914691236517205 15 44"
cat > "$TMP/c.lyx" <<'EOF'
import std.io;
type Percent = int64 range 0..100;
fn h(a: int64): int64 { var p: Percent := a; return p; }
fn main(): int64 { PrintLn(h(150)); return 0; }
EOF
if baue; then
  got="$(timeout 5 "$TMP/c" 2>&1)"; rc=$?
  if [ $rc -ne 0 ] && echo "$got" | grep -q 'Percent'; then ok range_pruefung_bleibt
  else no range_pruefung_bleibt "rc=$rc '$got'"; fi
else no range_pruefung_bleibt "compile: $(grep -i error "$TMP/c.log" | head -1)"; fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
