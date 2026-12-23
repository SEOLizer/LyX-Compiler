#!/usr/bin/env bash
# tests/cast_units_3897_test.sh — #3897: `as`/`is` in einer Unit muss Klassen
# kennen, die erst spaeter uebersetzt werden (x86-64 verglich nur die bis dahin
# bekannten: "invalid cast"). Interface- und Klassenziel, beide Seiten.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$(dirname "$0")/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/ii.lyx" <<'LYX'
pub type I = interface { fn v(): int64; };
pub type A = class { x: int64; };
pub type B = class extends A { y: int64; virtual fn w(): int64 { return 1; } };
LYX
cat > "$TMP/uu.lyx" <<'LYX'
import ii;
pub fn ausZahl(n: int64): int64 { var j: I := n as I; return j.v(); }
pub fn ausKlasse(a: A): int64 { var j: I := a as I; return j.v(); }
pub fn runter(a: A): int64 { var b: B := a as B; return b.w(); }
pub fn istI(a: A): int64 { if a is I { return 1; } return 0; }
pub fn istB(a: A): int64 { if a is B { return 1; } return 0; }
pub fn weichI(a: A): int64 { var j: I? := a as? I; if j == null { return 0; } return 1; }
LYX
cat > "$TMP/mm.lyx" <<'LYX'
import ii;
import uu;
type C = class extends B implements I { fn v(): int64 { return 7; } override fn w(): int64 { return 3; } };
type D = class extends A { z: int64; };
fn main(): int64 {
    var c: C := new C();
    var i: I := c as I;
    PrintLn(ausZahl(i as int64));
    PrintLn(ausKlasse(c as A));
    PrintLn(runter(c as A));
    PrintLn(istI(c as A));
    PrintLn(istB(c as A));
    PrintLn(weichI(c as A));
    var d: D := new D();
    PrintLn(istI(d as A));
    PrintLn(istB(d as A));
    PrintLn(weichI(d as A));
    PrintLn(ausKlasse(d as A));
    return 0;
}
LYX
SOLL=$'7\n7\n3\n1\n1\n1\n0\n0\n0\ninvalid cast'

lauf() { # name target qemu
    local bin="$TMP/m_$1" aus
    if ! "$LYXC" "$TMP/mm.lyx" -I "$TMP" --std-path="$ROOT" $2 -o "$bin" >"$TMP/c.log" 2>&1; then
        no "$1: uebersetzt nicht"; tail -5 "$TMP/c.log"; return; fi
    aus="$(ulimit -v 4000000; timeout 20 $3 "$bin" 2>&1)"
    if [ "$aus" = "$SOLL" ]; then ok "$1"; else no "$1: $(echo "$aus" | tr '\n' ' ')"; fi
}
lauf x86_64 "" ""
for z in "arm64:${QEMU_ARM64:-qemu-fehlt}" "riscv64:${QEMU_RISCV64:-qemu-fehlt}"; do
    if command -v "${z#*:}" >/dev/null; then lauf "${z%:*}" "--target=${z%:*}" "${z#*:}"; else echo "SKIP ${z%:*}"; fi
done
# Vorkompilierte Units (Objektabbild, ohne Quelle): der Vergleich entsteht auch
# beim Einbindenden. `P` ist ein privater Implementierer der Unit.
mkdir "$TMP/lyu"; cp "$TMP/ii.lyx" "$TMP/mm.lyx" "$TMP/uu.lyx" "$TMP/lyu/"
cat >> "$TMP/lyu/uu.lyx" <<'LYX'
type P = class implements I { fn v(): int64 { return 9; } };
pub fn privat(): int64 { var p: P := new P(); var i: I := p as I; return ausZahl(i as int64); }
LYX
sed -i 's/    return 0;/    PrintLn(privat());\n    return 0;/' "$TMP/lyu/mm.lyx"
for u in ii uu; do
    "$LYXC" "$TMP/lyu/$u.lyx" --compile-unit --with-objcode -I "$TMP/lyu" --std-path="$ROOT" -o "$TMP/lyu/$u.lyu" >"$TMP/c.log" 2>&1 || { no "lyu: $u"; tail -5 "$TMP/c.log"; }
    rm -f "$TMP/lyu/$u.lyx"
done
# der Abbruch am Ende von main beendet das Programm: privat() davor
sed -i '/PrintLn(ausKlasse(d as A));/d' "$TMP/lyu/mm.lyx"
if "$LYXC" "$TMP/lyu/mm.lyx" -I "$TMP/lyu" --std-path="$ROOT" -o "$TMP/lyu/m" >"$TMP/c.log" 2>&1; then
    aus="$(ulimit -v 4000000; timeout 20 "$TMP/lyu/m" 2>&1)"
    if [ "$aus" = $'7\n7\n3\n1\n1\n1\n0\n0\n0\n9' ]; then ok lyu; else no "lyu: $(echo "$aus" | tr '\n' ' ')"; fi
else no "lyu: uebersetzt nicht"; tail -5 "$TMP/c.log"; fi

# Gleichnamige Klassen: privat in der Unit, eigene in der Wurzel.
mkdir "$TMP/priv"
cat > "$TMP/priv/q.lyx" <<'LYX'
pub type B = class { virtual fn v(): int64 { return 1; } };
type K = class extends B { override fn v(): int64 { return 2; } };
pub fn mach(): B { var k: K := new K(); return k as B; }
pub fn istK(b: B): int64 { if b is K { return 1; } return 0; }
LYX
cat > "$TMP/priv/m.lyx" <<'LYX'
import q;
type K = class extends B { override fn v(): int64 { return 3; } };
fn main(): int64 {
    var k: K := new K();
    PrintLn(istK(mach()));
    PrintLn(istK(k as B));
    var x: B := mach();
    if x is K { PrintLn(1); } else { PrintLn(0); }
    return 0;
}
LYX
if "$LYXC" "$TMP/priv/m.lyx" -I "$TMP/priv" --std-path="$ROOT" -o "$TMP/priv/m" >"$TMP/c.log" 2>&1; then
    aus="$(ulimit -v 4000000; timeout 20 "$TMP/priv/m" 2>&1)"
    if [ "$aus" = $'1\n0\n0' ]; then ok privat; else no "privat: $(echo "$aus" | tr '\n' ' ')"; fi
else no "privat: uebersetzt nicht"; tail -5 "$TMP/c.log"; fi
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
