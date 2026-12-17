#!/usr/bin/env bash
# tests/f32_feldelement_ganzzahl_3421_test.sh — #3421: `v.f[0] := 2` an ein [N]f32-Feldelement
# legte das Bitmuster der Ganzzahl ab (denormale Zahl, gelesen ~0) -- x86 UND arm64/riscv64.
# Gemessen: (2 + 3.5) * 10 == 55 (vorher 35), dazu Gegenseiten: ein f64-Feld-Element und ein
# f64-Array-Element mit Ganzzahlzuweisung bleiben richtig, und eine ECHTE f32-Zahl (3.5) bleibt es.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"   # #2048: Emulatorname nur dort suchen
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cat > "$TMP/f.lyx" <<'LYX'
type V = struct { f: [4]f32; d: [2]f64; n: int64; };
fn main(): int64 {
  var v: V;
  v.f[0] := 2;
  v.f[1] := 3.5;
  v.d[0] := 4;
  v.d[1] := 0.5;
  var s: f32 := v.f[0] + v.f[1];
  var t: f64 := v.d[0] + v.d[1];
  return (s * 10.0) as int64 + (t * 10.0) as int64 * 100;
}
LYX
for t in x86_64 arm64 riscv64; do
  case $t in arm64) run="$QEMU_ARM64";; riscv64) run="$QEMU_RISCV64";; *) run="";; esac
  if [ "$t" != x86_64 ] && [ -z "$run" ]; then echo "SKIP $t: kein Emulator (lib/qemu.sh)"; continue; fi
  if [ -n "$run" ] && ! command -v $run >/dev/null; then echo "SKIP $t: $run fehlt"; continue; fi
  if ! "$LYXC" --target=$t --std-path="$ROOT" "$TMP/f.lyx" -o "$TMP/f_$t" >"$TMP/f_$t.log" 2>&1; then no "$t: uebersetzt" "$(grep -iE 'error|lyxc:' "$TMP/f_$t.log" | head -1)"; continue; fi
  ( ulimit -c 0; ulimit -v 4000000; $run "$TMP/f_$t" ) >/dev/null 2>&1; rc=$?
  # 55 + 45*100 = 4555; Exitcode 8 Bit: 4555 % 256 = 203
  [ "$rc" = 203 ] && ok "$t: Ganzzahl an f32-/f64-Feldelement wird gewandelt (rc 203)" || no "$t: f32-Feldelement" "rc $rc statt 203"
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
