#!/usr/bin/env bash
# tests/generic_cast_3805_test.sh -- #3805: `x as T` in einer generischen Funktion.
# Auf arm64/riscv64 wurde das Ziel `T` nicht durch das Typargument ersetzt: mit T=f64
# lief der Ganzzahlweg (FTOI), der Wert kam als Bitmuster 2 und las sich als 0.0.
# Gemessen wird der WERT auf allen drei Zielen. Die x86-64-Haelfte des Issues
# (`conv<int64>(2.5)` mit Rueckgabetyp f64 "liefert 0") ist ein ungueltiges Programm:
# die Ganzzahl 2 liegt als f64-Bitmuster, also 1e-323 -- mit Rueckgabetyp T gilt 2.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"; . "$ROOT/tests/lib/qemu.sh"; . "$ROOT/tests/lib/ir_ziele.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
cat > "$TMP/g.lyx" <<'LYX'
fn conv<T>(x: f64): T { return x as T; }
fn main(): int64 {
  var a: f64 := conv<f64>(2.5);
  PrintF64(a);
  var b: int64 := conv<int64>(2.5);
  PrintLn(b);
  var c: int64 := conv<int64>(0.0 - 7.9);
  PrintLn(c);
  return 0;
}
LYX
ziele_lauf "$TMP/g.lyx"
WANT=$'2.500000\n2\n-7'
for z in x86 arm64 riscv64; do
  eval "o=\$OUT_$z"
  if [ "$o" = "$WANT" ]; then echo "PASS $z: x as T mit T=f64/int64"; else echo "FAIL $z: erwartet [$WANT], war [$o]"; FAIL=$((FAIL+1)); fi
done
[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
