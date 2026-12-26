#!/usr/bin/env bash
# tests/lyu_ohne_quelle_4102_test.sh — #4102: flat/packed-Structs (mit at()) und
# Structs mit Methoden fehlten in der .lyu: "Quelle der importierten Unit nicht
# lesbar". Nur die .lyu liegt beim Programm; gemessen wird die Ausgabe bzw. der Wert.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
no() { echo "FAIL $1"; FAIL=1; }
# <name> <Erwartung>; liest $TMP/<name>/{k,m}.lyx. Nur die .lyu liegt beim Programm.
fall() {
  local d="$TMP/$1" z cf mf
  for z in x86_64 arm64 riscv64; do
    cf="--with-objcode"; mf=""
    [ $z = x86_64 ] || { cf="--target=$z"; mf="--target=$z"; }
    mkdir -p "$d/$z"; cp "$d/m.lyx" "$d/$z/"
    if ! (ulimit -v 8000000; timeout 90 "$LYXC" $cf --std-path="$ROOT" --compile-unit "$d/k.lyx" -o "$d/$z/k.lyu") >"$d/log" 2>&1; then
      no "$1 $z: compile-unit $(grep -i error "$d/log" | head -2)"; continue; fi
    if ! (cd "$d/$z" && ulimit -v 8000000 && timeout 90 "$LYXC" $mf --std-path="$ROOT" -I. m.lyx -o m) >"$d/log" 2>&1; then
      no "$1 $z: $(grep -i error "$d/log" | head -2)"; continue; fi
    case $z in
      x86_64) "$d/$z/m" ;;
      arm64) [ -z "$QEMU_ARM64" ] && { echo "SKIP $1 $z"; continue; }; "$QEMU_ARM64" "$d/$z/m" ;;
      riscv64) [ -z "$QEMU_RISCV64" ] && { echo "SKIP $1 $z"; continue; }; "$QEMU_RISCV64" "$d/$z/m" ;;
    esac
    rc=$?
    [ $rc -eq "$2" ] && echo "PASS $1 $z" || no "$1 $z: rc=$rc statt $2"
  done
}

mkdir -p "$TMP/packed" "$TMP/methoden"
cat > "$TMP/packed/k.lyx" <<'EOF'
unit k;
pub type R = packed struct { status: int8; ctrl: int16 at(2); w: int32; };
pub type F = flat struct { a: int8; b: int8; };
type Q = packed struct { x: int8; y: int16; };
pub type J = class { q: Q; z: int64; };
pub fn mk(): J { var j: J := new J(); j.q.x := 1; j.q.y := 2; j.z := 4; return j; }
pub fn fill(): R { var r: R; r.status := 3; r.ctrl := 300; r.w := 70000; return r; }
EOF
cat > "$TMP/packed/m.lyx" <<'EOF'
import k;
fn main(): int64 {
  var r: R := fill(); var f: F; f.b := 9; var j: J := mk();
  if ((r.status as int64) != 3 || (r.ctrl as int64) != 300 || (r.w as int64) != 70000 || (f.b as int64) != 9) { return 1; }
  return (j.q.y as int64) * 10 + (j.q.x as int64) + j.z;
}
EOF
fall packed 25
cat > "$TMP/methoden/k.lyx" <<'EOF'
unit k;
pub type S = struct { a: int64; fn m(): int64 { return self.a * 2; } fn z(x: int64): int64 { return x + 1; } };
type P = struct { b: int64; fn h(): int64 { return self.b; } };
pub type J = class { p: P; fn g(): int64 { return self.p.h(); } };
pub fn mk(): J { var j: J := new J(); j.p.b := 5; return j; }
EOF
printf 'import k;\nfn main(): int64 { var s: S; s.a := 10; var j: J := mk(); return s.m() + s.z(0) + j.g(); }\n' > "$TMP/methoden/m.lyx"
fall methoden 26
exit $FAIL
