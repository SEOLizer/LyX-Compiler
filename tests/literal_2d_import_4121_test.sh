#!/usr/bin/env bash
# tests/literal_2d_import_4121_test.sh — #4121: ein [N][M]T-Literal an einen
# importierten oder generischen Parameter liegt flach wie beim lokalen Aufruf
# (bis 1.3.16A las der Aufgerufene Zeilenzeiger). Gemessen wird der WERT.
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

cat > "$TMP/m5.lyx" <<'EOF'
unit m5;
pub type P = struct { x: int64; };
pub fn c(p: [2][2]int64): int64 { return p[0][1]*10+p[1][0]; }
pub fn w(p: [2][2]int32): int64 { return (p[0][1]*10+p[1][0]) as int64; }
pub fn fl(p: [2][2]f64): f64 { return p[0][1]*10.0+p[1][0]; }
pub fn st(p: [2][2]P): int64 { return p[0][1].x*10+p[1][0].x; }
pub type C = class { pub fn m(p: [2][2]int64): int64 { return p[0][1]*10+p[1][0]; } static fn s(p: [2][2]int64): int64 { return p[0][1]*10+p[1][0]; } };
pub fn gg<T>(x: T, p: [2][2]int64): int64 { return p[0][1]*10+p[1][0]; }
pub fn gn<T>(x: T, p: [2]int32): int64 { return (p[0]*10+p[1]) as int64; }
EOF
cat > "$TMP/imp.lyx" <<'EOF'
import m5;
fn main(): int64 {
  PrintLn(c([[1,2],[3,4]])); PrintLn(w([[1,2],[3,4]])); PrintLn(fl([[1.0,2.0],[3.0,4.0]]));
  PrintLn(st([[P{x:1},P{x:2}],[P{x:3},P{x:4}]]));
  var o: C := new C(); PrintLn(o.m([[1,2],[3,4]]));
  var o2 := new C(); PrintLn(o2.m([[1,2],[3,4]]));
  PrintLn(C.s([[1,2],[3,4]]));
  PrintLn(gg<int64>(0, [[1,2],[3,4]]));
  PrintLn(gn<int64>(0, [1,2]));
  var fp: fn([2][2]int64): int64 := c; PrintLn(fp([[1,2],[3,4]]));
  return 0;
}
EOF
cat > "$TMP/gen.lyx" <<'EOF'
fn h<T>(x: T, p: [2][2]int64): int64 { return p[0][1]*10+p[1][0]; }
fn main(): int64 { PrintLn(h<int64>(0, [[1,2],[3,4]])); var v: [2][2]int64 := [[1,2],[3,4]]; PrintLn(h<int64>(0, v)); return 0; }
EOF

pruefe() {  # name, datei, soll (Zeilen mit | getrennt)
  local t r aus rc
  for t in linux arm64 riscv; do
    rm -f "$TMP/p"
    if ! ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" --target=$t -I "$TMP" "$TMP/$2" -o "$TMP/p" ) >"$TMP/bl.log" 2>&1; then
      nok "$1 [$t]: uebersetzt nicht ($(grep -m1 -i 'error' "$TMP/bl.log"))"; continue
    fi
    case $t in linux) r="";; arm64) r="$QEMU_ARM64";; riscv) r="$QEMU_RISCV64";; esac
    aus="$(timeout 30 $r "$TMP/p" 2>/dev/null | tr '\n' '|')"; rc=$?
    if [ "$aus" = "$3" ] && [ "$rc" = "0" ]; then ok "$1 [$t]"; else nok "$1 [$t]: [$aus] rc=$rc statt [$3]"; fi
  done
}

pruefe "importiert" imp.lyx "23|23|23.000000|23|23|23|23|23|12|23|"
pruefe "generisch lokal" gen.lyx "23|23|"
echo "literal_2d_import_4121: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
