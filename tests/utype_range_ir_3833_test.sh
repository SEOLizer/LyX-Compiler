#!/usr/bin/env bash
# tests/utype_range_ir_3833_test.sh -- #3833/#3894: `utype ... range`/`wraps` auf arm64/riscv64.
# Erst still ignoriert, dann laut abgewiesen, seit #3894 durchgesetzt. Beide Seiten:
# wraps rechnet um, range bricht ab, ein utype ohne Grenzen bleibt unberuehrt.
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
cat > "$TMP/r.lyx" <<'LYX'
dim G;
utype Pct: G = 1 range 0..100;
fn calc(): int64 { return 700; }
fn main(): int64 { var p: Pct := calc(); PrintLn(p as int64); return 0; }
LYX
cat > "$TMP/w.lyx" <<'LYX'
dim G;
utype Deg: G = 1 wraps 0..99;
fn calc(): int64 { return 150; }
fn main(): int64 { var w: Deg := calc(); PrintLn(w as int64); return 0; }
LYX
cat > "$TMP/o.lyx" <<'LYX'
dim G;
utype Frei: G = 1;
fn calc(): int64 { return 150; }
fn main(): int64 { var w: Frei := calc(); PrintLn(w as int64); return 0; }
LYX
ziele_lauf "$TMP/w.lyx"
for z in x86 arm64 riscv64; do eval "o=\$OUT_$z"; if [ "$o" = 50.000000 ] || [ "$o" = 50 ]; then pass "$z: wraps rechnet 150 -> 50"; else fail "$z: wraps [$o]"; fi; done
ziele_lauf "$TMP/r.lyx"
for z in x86 arm64 riscv64; do eval "rc=\$RC_$z"; eval "b=\$BRC_$z"; if [ "$b" = 0 ] && [ "$rc" != 0 ]; then pass "$z: range bricht ab"; else fail "$z: range bau $b lauf $rc"; fi; done
ziele_lauf "$TMP/o.lyx"
for z in x86 arm64 riscv64; do eval "o=\$OUT_$z"; if [ "$o" = 150 ]; then pass "$z: utype ohne Grenzen laeuft (150)"; else fail "$z: utype ohne Grenzen [$o]"; fi; done
[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
