#!/usr/bin/env bash
# tests/utype_range_ir_3833_test.sh -- #3833: `utype ... range`/`wraps` wurde auf arm64/riscv64
# still ignoriert (700 durch `range 0..100`, 150 durch `wraps 0..99`, rc 0). Die Pruefung
# haengt auf x86-64 an f64-Einheitenwerten (cg_emitUtypeRange), die der IR-Weg nicht
# kennt -- wie bei `saturates` (#2898) weist er die Deklaration jetzt laut ab. Beide
# Seiten: ein utype OHNE Grenzen und x86-64 bleiben unberuehrt, x86-64 setzt sie weiter durch.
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
for t in arm64 riscv64; do
  for f in r w; do
    rm -f "$TMP/x.$t"; "$LYXC" "$TMP/$f.lyx" --target=$t -o "$TMP/x.$t" > "$TMP/l" 2>&1; rc=$?
    if [ $rc != 0 ] && grep -q "nicht umgesetzt.*#3833" "$TMP/l" && [ ! -e "$TMP/x.$t" ]; then pass "$t weist utype ($f) laut ab"; else fail "$t: utype ($f) rc $rc"; fi
  done
done
ziele_lauf "$TMP/o.lyx"
for z in x86 arm64 riscv64; do eval "o=\$OUT_$z"; if [ "$o" = 150 ]; then pass "$z: utype ohne Grenzen laeuft (150)"; else fail "$z: utype ohne Grenzen [$o]"; fi; done
"$LYXC" "$TMP/w.lyx" -o "$TMP/w86" > /dev/null 2>&1; [ "$("$TMP/w86")" = 50 ] && pass "x86-64: wraps rechnet 150 -> 50" || fail "x86-64: wraps"
"$LYXC" "$TMP/r.lyx" -o "$TMP/r86" > /dev/null 2>&1; "$TMP/r86" > /dev/null 2>&1; [ $? != 0 ] && pass "x86-64: range bricht ab" || fail "x86-64: range bricht nicht ab"
[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
