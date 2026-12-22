#!/usr/bin/env bash
# tests/print_typ_ir_3856_3881_test.sh -- #3881: PrintLn(s[1]) auf einem pchar und
# #3856: PrintLn(peek32f(p)) meldeten auf arm64/riscv64 "Typ nicht bestimmbar", x86-64
# gibt 98 bzw. 1.500000 aus. Dazu #3856 (2): `var k: int64 := sqrt(1.0)` -- f64 in eine
# int64-Variable -- nahm sema auf allen Zielen still an (Bitmuster 4607182418800017408).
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
cat > "$TMP/p.lyx" <<'LYX'
fn main(): int64 {
  var s: pchar := "ab"; PrintLn(s[1]);
  var p: int64 := mmap(0, 4096, 3, 34, -1, 0); poke32f(p, 1.5); PrintLn(peek32f(p));
  return 0;
}
LYX
ziele_lauf "$TMP/p.lyx"
WANT=$'98\n1.500000'
for z in x86 arm64 riscv64; do
  eval "o=\$OUT_$z"
  if [ "$o" = "$WANT" ]; then pass "$z: PrintLn(s[1]) und PrintLn(peek32f)"; else fail "$z: erwartet [98 1.500000], war [$(echo $o)] ($(head -1 $TMP/log_$z))"; fi
done
cat > "$TMP/k.lyx" <<'LYX'
fn main(): int64 { var k: int64 := sqrt(1.0); PrintLn(k); return 0; }
LYX
for z in x86_64 arm64 riscv64; do
  "$LYXC" "$TMP/k.lyx" --target=$z -o "$TMP/k.$z" > "$TMP/k.log" 2>&1; rc=$?
  if [ $rc != 0 ] && grep -q "int64 erwartet, f64 gegeben" "$TMP/k.log"; then pass "$z: f64 in int64-Variable wird abgewiesen"; else fail "$z: sqrt() in int64-Variable angenommen (rc $rc)"; fi
done
# Gegenprobe: dieselbe Zeile mit f64-Variable uebersetzt
cat > "$TMP/k2.lyx" <<'LYX'
fn main(): int64 { var k: f64 := sqrt(4.0); PrintF64(k); return 0; }
LYX
"$LYXC" "$TMP/k2.lyx" -o "$TMP/k2" > "$TMP/k.log" 2>&1 && [ "$("$TMP/k2")" = "2.000000" ] && pass "var k: f64 := sqrt(4.0) gilt weiter" || fail "var k: f64 := sqrt(4.0)"
[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
