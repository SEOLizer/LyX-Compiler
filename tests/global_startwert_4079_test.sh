#!/usr/bin/env bash
# tests/global_startwert_4079_test.sh -- #4079: berechnete globale Startwerte laufen vor main,
# Units zuerst, dann Deklarationsreihenfolge (ebnf.md 20.1); auch dynamische Arrays.
set -uo pipefail
ulimit -c 0
ulimit -s 8192
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
FAIL=0
pruef() {
  local z t run got
  for z in linux arm64 riscv64; do
    [ "$z" = arm64 ] && [ -z "$QEMU_ARM64" ] && { echo "HINWEIS: kein qemu-aarch64"; continue; }
    [ "$z" = riscv64 ] && [ -z "$QEMU_RISCV64" ] && { echo "HINWEIS: kein qemu-riscv64"; continue; }
    t=""; [ "$z" = linux ] || t="--target=$z"
    rm -f "$TMP/p.bin"
    "$LYXC" "$TMP/$1.lyx" --std-path="$ROOT" $t -o "$TMP/p.bin" >"$TMP/c.log" 2>&1
    [ -f "$TMP/p.bin" ] || { echo "FAIL $1 ($z) uebersetzt nicht: $(grep -m2 -i 'error\|lyxc:' "$TMP/c.log")"; FAIL=1; continue; }
    run=""; [ "$z" = arm64 ] && run="$QEMU_ARM64"; [ "$z" = riscv64 ] && run="$QEMU_RISCV64"
    got="$(timeout 60 $run "$TMP/p.bin" 2>&1)"
    if [ "$got" != "$2" ]; then echo "FAIL $1 ($z): '$got' statt '$2'"; FAIL=1; else echo "PASS $1 ($z)"; fi
  done
}
cat > gu.lyx <<'EOF'
unit gu;
fn h(): int64 { return 6; }
pub var uv: int64 := h() * 7;
EOF
cat > g.lyx <<'EOF'
import src.std.io;
import gu;
var x: int64 := y + 1;
var y: int64 := h();
var z: int64 := y + uv;
var narrow: int8 := y + 120;
fn h(): int64 { return 10; }
fn mkA(): int64[] { var r: int64[] := [8]; return r; }
var d: int64[] := mkA();
fn main(): int64 {
  PrintLn(x); PrintLn(y); PrintLn(z); PrintLn(narrow);
  PrintLn(len(d)); PrintLn(d[0]); push(d, 3); PrintLn(d[1]); return 0;
}
EOF
pruef g $'1\n10\n52\n-126\n1\n8\n3'
exit $FAIL
