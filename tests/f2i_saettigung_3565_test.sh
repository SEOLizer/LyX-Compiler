#!/usr/bin/env bash
# tests/f2i_saettigung_3565_test.sh — #3565: f64 -> int64 saettigt, NaN -> 0.
#
# Wirkung am Erzeugnis: Laufzeitwandlung (f as int64, fToInt) und Konstantenfaltung
# (con K := f as int64) ergeben auf x86-64, arm64 und riscv64 dieselben Werte.
# Vorher: x86-64 gab fuer NaN, +1e36, -1e36 und +inf -2^63; riscv64 gab NaN als 2^63-1.
# arm64 und riscv64 laufen unter qemu.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt — NICHT gemessen"; exit 1; fi

cat > "$TMP/laufz.lyx" <<'LYX'
unit main;
fn conv(f: f64): int64 { return f as int64; }
fn main(): int64 {
    var z: f64 := 0.0;
    var nan: f64 := z / z;
    var big: f64 := 1000000000000000000000000000000000000.0;
    var neg: f64 := 0.0 - 1000000000000000000000000000000000000.0;
    var inf: f64 := 1.0 / z;
    PrintInt(conv(nan)); PrintStr(" ");
    PrintInt(conv(big)); PrintStr(" ");
    PrintInt(conv(neg)); PrintStr(" ");
    PrintInt(conv(inf)); PrintStr(" ");
    PrintInt(conv(2.5)); PrintStr(" ");
    PrintInt(conv(0.0 - 2.5)); PrintStr("\n");
    return 0;
}
LYX
cat > "$TMP/konst.lyx" <<'LYX'
unit main;
con A: int64 := 1000000000000000000000000000000000000.0 as int64;
con B: int64 := (0.0 - 1000000000000000000000000000000000000.0) as int64;
con C: int64 := 2.5 as int64;
fn main(): int64 { PrintInt(A); PrintStr(" "); PrintInt(B); PrintStr(" "); PrintInt(C); PrintStr("\n"); return 0; }
LYX
SOLL_L="0 9223372036854775807 -9223372036854775808 9223372036854775807 2 -2"
SOLL_K="9223372036854775807 -9223372036854775808 2"

for z in x86_64 arm64 riscv64; do
  flag=""; emu=""
  [ $z = arm64 ] && { flag="--target=arm64"; emu="$QEMU_ARM64"; }
  [ $z = riscv64 ] && { flag="--target=riscv64"; emu="$QEMU_RISCV64"; }
  for f in laufz konst; do
    if ! "$LYXC" $flag "$TMP/$f.lyx" --std-path="$ROOT" -o "$TMP/$f.$z" >"$TMP/$f.$z.log" 2>&1; then
      nok "$z $f uebersetzt nicht"; continue; fi
    if [ -n "$emu" ]; then got=$($emu "$TMP/$f.$z" 2>&1); else got=$("$TMP/$f.$z" 2>&1); fi
    rc=$?
    want=$SOLL_L; [ $f = konst ] && want=$SOLL_K
    got=${got% }
    if [ "$rc" = 0 ] && [ "$got" = "$want" ]; then ok "$z $f"; else nok "$z $f: rc=$rc erhalten='$got' erwartet='$want'"; fi
  done
done

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
