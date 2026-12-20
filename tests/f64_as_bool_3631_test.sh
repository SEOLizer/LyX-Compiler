#!/usr/bin/env bash
# tests/f64_as_bool_3631_test.sh — #3631: `x as bool` aus f64 ist (x != 0.0).
# Gemessen wird die AUSGABE des Programms, nicht das Vorhandensein: NaN -> 1,
# -0.0 -> 0, 0.0 -> 0, 0.5 -> 1, 2.5 -> 1. Vorher gaben Laufzeitoperanden die
# IEEE-Bits zurueck (0.5 -> 4602678819172646912). Gegenprobe: Konstantenoperand
# (Literal) und `con`-Initialisierer liefern dieselben Werte.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/lauf.lyx" <<'LYX'
unit main;
fn ist(x: f64): int64 { var b: bool := x as bool; return b as int64; }
fn main(): int64 {
  var z: f64 := 0.0;
  var m: f64 := -1.0;
  var nan: f64 := z / z;
  var nz: f64 := z * m;
  PrintLn(ist(nan)); PrintLn(ist(nz)); PrintLn(ist(z)); PrintLn(ist(0.5)); PrintLn(ist(2.5));
  var c1: bool := 0.5 as bool; PrintLn(c1 as int64);
  var c2: bool := 0.0 as bool; PrintLn(c2 as int64);
  return 0;
}
LYX
cat > "$TMP/con.lyx" <<'LYX'
unit main;
con K: bool := 0.5 as bool;
con L: bool := 0.0 as bool;
fn main(): int64 { PrintLn(K as int64); PrintLn(L as int64); return 0; }
LYX

(cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/lauf.lyx" -o "$TMP/lauf.bin") >"$TMP/log1" 2>&1; rc1=$?
if [ $rc1 = 0 ] && [ "$("$TMP/lauf.bin")" = "$(printf '1\n0\n0\n1\n1\n1\n0')" ]; then ok "Laufzeit-, Konstanten-Operand: NaN 1, -0.0 0, 0.0 0, 0.5 1, 2.5 1"
else no "Laufzeit-, Konstanten-Operand (rc=$rc1): $("$TMP/lauf.bin" 2>&1 | tr '\n' ' ')"; fi

(cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/con.lyx" -o "$TMP/con.bin") >"$TMP/log2" 2>&1; rc2=$?
if [ $rc2 = 0 ] && [ "$("$TMP/con.bin")" = "$(printf '1\n0')" ]; then ok "con-Initialisierer 0.5 als bool: 1, 0.0: 0"
else no "con-Initialisierer (rc=$rc2): $(tr '\n' ' ' < "$TMP/log2")"; fi

# Gegenmessung auf den IR-Zielen (arm64, riscv) unter qemu; ohne qemu entfaellt sie.
. "$ROOT/tests/lib/qemu.sh"
if [ -n "$QEMU_ARM64" ] && [ -n "$QEMU_RISCV64" ]; then
  for pr in "linux-arm64 $QEMU_ARM64" "linux-riscv64 $QEMU_RISCV64"; do
    set -- $pr
    (cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target=$1 "$TMP/lauf.lyx" -o "$TMP/lauf.$1") >"$TMP/log3" 2>&1; rc3=$?
    if [ $rc3 = 0 ] && [ "$(timeout 20 $2 "$TMP/lauf.$1")" = "$(printf '1\n0\n0\n1\n1\n1\n0')" ]; then ok "$1 unter $2: gleiche Werte"
    else no "$1 unter $2 (rc=$rc3)"; fi
  done
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
