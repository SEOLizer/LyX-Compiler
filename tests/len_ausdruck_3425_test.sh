#!/usr/bin/env bash
# tests/len_ausdruck_3425_test.sh — #3425: x86 len() auf einen Ausdruck, der weder Bezeichner noch
# Feld war, lieferte still 0 (len([7,8,9,10]) == 0, len(f()) == 0). Jetzt: Array-Literal zaehlt
# (42 = 4*10 + 2, wie arm64/riscv64 unter qemu), alles andere bricht laut ab (rc 1 + Meldung),
# statt eine Null zu liefern. Beide Seiten: das Literal liefert den Wert, der Aufruf meldet.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"   # #2048: Emulatorname nur dort suchen
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cat > "$TMP/lit.lyx" <<'LYX'
fn main(): int64 {
  var b: int64[] := [4,5];
  return len([7,8,9,10]) * 10 + len(b);
}
LYX
cat > "$TMP/call.lyx" <<'LYX'
fn mk(): int64[] { var a: int64[] := [1,2,3]; return a; }
fn main(): int64 { return len(mk()); }
LYX
for t in x86_64 arm64 riscv64; do
  case $t in arm64) run="$QEMU_ARM64";; riscv64) run="$QEMU_RISCV64";; *) run="";; esac
  if [ "$t" != x86_64 ] && [ -z "$run" ]; then echo "SKIP $t: kein Emulator (lib/qemu.sh)"; continue; fi
  if [ -n "$run" ] && ! command -v $run >/dev/null; then echo "SKIP $t: $run fehlt"; continue; fi
  if ! "$LYXC" --target=$t --std-path="$ROOT" "$TMP/lit.lyx" -o "$TMP/lit_$t" >"$TMP/lit_$t.log" 2>&1; then no "$t: Literal uebersetzt" "$(grep -iE 'error|lyxc:' "$TMP/lit_$t.log" | head -1)"; continue; fi
  ( ulimit -c 0; ulimit -v 4000000; $run "$TMP/lit_$t" ); rc=$?
  [ "$rc" = 42 ] && ok "$t: len(Array-Literal) + len(Variable) == 42" || no "$t: len(Literal)" "rc $rc statt 42"
done
"$LYXC" --std-path="$ROOT" "$TMP/call.lyx" -o "$TMP/call" >"$TMP/call.log" 2>&1; rc=$?
if [ "$rc" != 0 ] && grep -q "len() auf einem Ausdruck" "$TMP/call.log"; then ok "x86_64: len(f()) wird laut abgelehnt (rc $rc)"; else no "x86_64: len(f())" "rc $rc, $(grep -i error "$TMP/call.log" | head -1)"; fi
echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
