#!/usr/bin/env bash
# tests/sizeof_if_layout_3636_test.sh — #3636: @if sizeof(Struct) rechnet dieselbe
# Groesse wie die Laufzeit. Vorher wertete @if fieldCnt*8 (16 fuer ein @packed
# Struct aus zwei int32, Laufzeit 8) und waehlte den falschen Zweig still.
# Gemessen wird die Ausgabe: Laufzeit-sizeof und Zweig stimmen; ein nicht
# flaches Layout (@packed) wird im @if laut abgewiesen. Gegenprobe: ein flaches
# Struct aus zwei int32 (Laufzeit 16) waehlt weiter den Zweig 16.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
bau() { (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$1" -o "$2") >"$TMP/log" 2>&1; echo $?; }

cat > "$TMP/flach.lyx" <<'LYX'
unit main;
struct P { a: int32; b: int32; }
@if(sizeof(P) == 16) { con W: int64 := 1; } @else { con W: int64 := 2; }
fn main(): int64 { PrintLn(sizeof(P)); PrintLn(W); return 0; }
LYX
rc=$(bau "$TMP/flach.lyx" "$TMP/flach.bin")
if [ "$rc" = 0 ] && [ "$("$TMP/flach.bin")" = "$(printf '16\n1')" ]; then ok "flaches Struct aus zwei int32: Laufzeit 16, @if-Zweig 16"
else no "flaches Struct aus zwei int32 (rc=$rc): $(tr '\n' ' ' < "$TMP/log")"; fi

cat > "$TMP/packed.lyx" <<'LYX'
unit main;
@packed struct R { a: int32; b: int32; }
@if(sizeof(R) == 16) { con W: int64 := 1; } @else { con W: int64 := 2; }
fn main(): int64 { PrintLn(sizeof(R)); PrintLn(W); return 0; }
LYX
rc=$(bau "$TMP/packed.lyx" "$TMP/packed.bin")
if [ "$rc" != 0 ] && grep -q "nicht rechenbar (#3636)" "$TMP/log"; then ok "@packed-Struct im @if: laut abgewiesen"
else no "@packed-Struct im @if: nicht laut abgewiesen (rc=$rc)"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
