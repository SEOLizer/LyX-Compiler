#!/usr/bin/env bash
# tests/eprint_ir_3837_test.sh -- #3837: EPrint/EPrintLn mit Zahlen, bool und mehreren
# Argumenten auf arm64/riscv64. Vorher: `EPrint(5)` las die 5 als Zeiger (rc 139),
# `EPrintLn(7)` gab nichts aus. Gemessen wird stderr (Wirkung) UND stdout (nichts
# darf dorthin gehen); x86-64 ist die Gegenprobe. Dazu: `Println` (Alias von PrintLn,
# "unbekannter Name" auf den IR-Zielen) und EPrintBool (kein Zeilenende, wie x86).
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
cat > "$TMP/e.lyx" <<'LYX'
fn main(): int64 {
  EPrint(5); EPrintLn(7); EPrint("a", 3, true); EPrintLn();
  EPrintLn("x", 0 - 12);
  EPrintBool(true); EPrintBool(false); EPrintLn();
  Println("stdout");
  PrintBool(true); PrintChar(66); PrintLn("");
  return 0;
}
LYX
ziele_lauf "$TMP/e.lyx"
WANT_ERR=$'57\na3true\nx-12\ntruefalse'
for z in x86 arm64 riscv64; do
  eval "o=\$OUT_$z"; e="$(cat "$TMP/err_$z")"; eval "rc=\$RC_$z"
  if [ "$e" = "$WANT_ERR" ] && [ "$o" = $'stdout\ntrue\nB' ] && [ "$rc" = 0 ]; then pass "$z: EPrint nach stderr"; else fail "$z: stderr [$(echo $e)] stdout [$o] rc $rc"; fi
done
[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
