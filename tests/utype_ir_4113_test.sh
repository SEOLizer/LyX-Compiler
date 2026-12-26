#!/usr/bin/env bash
# tests/utype_ir_4113_test.sh -- #4113 (Teil): `match`-Wert und importierte `pub var`/`con` mit
# Einheit auf arm64/riscv64; `match` mit f64-Faellen ist f64 (auch x86).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"; . "$ROOT/tests/lib/qemu.sh"; . "$ROOT/tests/lib/ir_ziele.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
mkdir -p "$TMP/u"; cd "$TMP" || exit 1
printf '%s\n' 'unit u.v;' 'pub dim L;' 'pub utype M: L = 1;' 'pub utype Km: L = 1000;' 'pub var gv: Km := 2;' 'pub con gc: Km := 3;' > u/v.lyx
printf '%s\n' 'import u.v;' 'fn main(): int64 { var a: M := gv; var b: M := gc; gv := a + b; PrintLn(a); PrintLn(b); PrintLn(gv); return 0; }' > iv.lyx
printf '%s\n' 'dim L;' 'utype M: L = 1;' 'fn main(): int64 { var k: M := 2; var n: int64 := 1; var r: M := match n { case 1 => k; case _ => 3 as M; }; PrintLn(r);' \
  ' var x: f64 := 1.5; var q := match n { case 1 => x; case _ => 2.5; }; PrintLn((q * 2.0) as int64); PrintLn(((match n { case 1 => x; case _ => 2.5; }) * 2.0) as int64); return 0; }' > ma.lyx
lauf() {
  local a q o
  for a in x86 arm64 riscv64; do
    rm -f p
    if [ $a = x86 ]; then "$LYXC" "$2" --std-path="$ROOT" -o p > log 2>&1; q=""
    else "$LYXC" "$2" --std-path="$ROOT" --target=$a -o p > log 2>&1; [ $a = arm64 ] && q="$QEMU_ARM64" || q="$QEMU_RISCV64"; fi
    o="$([ -x p ] && $q ./p 2>&1 | tr '\n' ' ')"
    [ "$o" = "$3 " ] && pass "$a: $1" || fail "$a: $1 -- [$o] statt [$3] $(grep -m1 error log)"
  done
}
lauf "importierte pub var/con mit Einheit" iv.lyx "2000.000000 3000.000000 5.000000"
lauf "match-Wert mit Einheit und f64" ma.lyx "2.000000 3 3"
echo "Summary: $FAIL FAIL"; [ $FAIL = 0 ]
