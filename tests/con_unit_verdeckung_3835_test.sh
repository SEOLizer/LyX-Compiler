#!/usr/bin/env bash
# tests/con_unit_verdeckung_3835_test.sh -- #3835: eine `con` des Hauptprogramms mit dem Namen
# einer `pub con` einer importierten Unit. Auf arm64/riscv64 lag sie im flachen
# Verzeichnis der Modulvariablen vor der der Unit: deren Funktion las 9 statt 5.
# Beide Seiten: die Unit liest ihre eigene, das Hauptprogramm seine eigene.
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
mkdir -p "$TMP/u"
cat > "$TMP/u/gl.lyx" <<'LYX'
unit u.gl;
pub con GLEICH := 5;
pub fn gl(): int64 { return GLEICH; }
LYX
cat > "$TMP/g.lyx" <<'LYX'
import u.gl;
con GLEICH := 9;
fn main(): int64 { PrintLn(gl()); PrintLn(GLEICH); return 0; }
LYX
ziele_lauf "$TMP/g.lyx" -I "$TMP"
WANT=$'5\n9'
for z in x86 arm64 riscv64; do
  eval "o=\$OUT_$z"
  if [ "$o" = "$WANT" ]; then pass "$z: Unit 5, Hauptprogramm 9"; else fail "$z: erwartet [5 9], war [$(echo $o)]"; fi
done
[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
