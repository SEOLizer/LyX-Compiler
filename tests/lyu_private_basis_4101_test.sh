#!/usr/bin/env bash
# tests/lyu_private_basis_4101_test.sh — #4101: pub-Ableitung privater Klassen und
# private Wert-Structs als Felder waren ueber eine .lyu unbenutzbar ("Layout weicht
# ab", x86 zusaetzlich "'A_h' ... ohne Objektcode"). Gemessen wird der WERT.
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

mkdir -p "$TMP/basis" "$TMP/kollision" "$TMP/feld"
cat > "$TMP/basis/k.lyx" <<'EOF'
unit k;
type P = struct { a: int64; b: int64; };
type R = abstract class { p: P; virtual abstract fn g(): int64; fn r(): int64 { return 5; } };
type A = class extends R { x: int64; override fn g(): int64 { return 3; } virtual fn w(): int64 { return self.x; } fn h(): int64 { return self.x + 1; } };
pub type J = class extends A { y: int64; };
pub fn use(a: J): int64 { return a.w() + a.g(); }
EOF
cat > "$TMP/basis/m.lyx" <<'EOF'
import k;
type M = class extends J { z: int64; override fn w(): int64 { return 9; } };
fn main(): int64 { var j: M := new M(); j.x := 10; j.y := 1; j.z := 2; var r: int64 := use(j) + j.h() + j.r() + j.y + j.z; dispose j; return r; }
EOF
fall basis 31

cat > "$TMP/kollision/k.lyx" <<'EOF'
unit k;
type A = class { x: int64; virtual fn w(): int64 { return 1; } fn h(): int64 { return 2; } };
pub type J = class extends A { };
pub fn f(): int64 { var a: J := new J(); return a.w() * 10 + a.h(); }
EOF
cat > "$TMP/kollision/m.lyx" <<'EOF'
import k;
type A = class { y: int64; fn h(): int64 { return 30; } };
fn main(): int64 { var a: A := new A(); var j: J := new J(); return f() + a.h() + j.h(); }
EOF
fall kollision 44

cat > "$TMP/feld/k.lyx" <<'EOF'
unit k;
type Q = struct { c: int64; };
type P = struct { a: int64; q: Q; };
pub type J = class { p: P; z: int64; };
pub fn mk(): J { var j: J := new J(); j.p.a := 3; j.p.q.c := 7; j.z := 4; return j; }
EOF
cat > "$TMP/feld/m.lyx" <<'EOF'
import k;
fn main(): int64 { var j: J := mk(); return j.p.a * 10 + j.p.q.c + j.z; }
EOF
fall feld 41

# Ring- und Selbstbezug in Feldtypen (der Schreiber darf nicht endlos rekursieren),
# private Interfaces an Basis und pub-Klasse, Enum/Alias.
mkdir -p "$TMP/ring" "$TMP/iface" "$TMP/enum"
cat > "$TMP/ring/k.lyx" <<'EOF'
unit k;
type P = struct { a: int64; n: ^P; };
type Q = struct { a: int64; r: ^S; };
type S = struct { q: Q; };
pub type J = class { p: P; s: S; z: int64; };
pub fn mk(): J { var j: J := new J(); j.p.a := 3; j.s.q.a := 2; j.z := 4; return j; }
EOF
printf 'import k;\nfn main(): int64 { var j: J := mk(); return j.p.a * 10 + j.s.q.a + j.z; }\n' > "$TMP/ring/m.lyx"
fall ring 36
cat > "$TMP/iface/k.lyx" <<'EOF'
unit k;
type I = interface { fn g(): int64; };
type A = class implements I { x: int64; fn g(): int64 { return 6; } };
pub type J = class extends A { y: int64; };
pub fn use(j: J): int64 { var i: I := j; return i.g() + j.x; }
EOF
printf 'import k;\nfn main(): int64 { var j: J := new J(); j.x := 3; j.y := 20; return use(j) + j.y; }\n' > "$TMP/iface/m.lyx"
fall iface 29
cat > "$TMP/enum/k.lyx" <<'EOF'
unit k;
enum E { A, B, C };
type T = int64;
pub type J = class { e: E; t: T; z: int64; };
pub fn mk(): J { var j: J := new J(); j.e := E.C; j.t := 5; j.z := 4; return j; }
EOF
printf 'import k;\nfn main(): int64 { var j: J := mk(); return j.t * 10 + j.z; }\n' > "$TMP/enum/m.lyx"
fall enum 54

# x86: gleichnamiger Typ zum privaten Interface -- laut abgewiesen, nicht Absturz.
d="$TMP/iface/x86_64"
printf 'import k;\ntype I = interface { fn h(): int64; };\nfn main(): int64 { var j: J := new J(); return use(j); }\n' > "$d/m2.lyx"
if (cd "$d" && ulimit -v 8000000 && timeout 90 "$LYXC" --std-path="$ROOT" -I. m2.lyx -o m2) >"$d/log2" 2>&1; then
  no "iface-kollision: nicht abgewiesen"
else
  grep -q "private Interface 'I'" "$d/log2" && echo "PASS iface-kollision" || no "iface-kollision: $(head -3 "$d/log2")"
fi
exit $FAIL
