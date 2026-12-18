#!/usr/bin/env bash
# tests/alias_gleichname_3521_test.sh -- #3521: gleichnamige Units im Namensraum.
# x86-64 setzte bei alias.f() ohne Argumente den Alias selbst als Argument ein,
# suchte Vorgabewerte nur unter dem nackten Namen und band unit-eigene Aufrufe
# an eine gleichnamige Marke der anderen Unit (bzw. an Muell).
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}; LYXC=$(readlink -f "$LYXC"); ROOT=$PWD
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
cat > "$T/eins4.lyx" <<'EOL'
unit eins4;
pub fn Wert(a: int64 = 1): int64 { return 10 + a; }
pub fn Innen(): int64 { return Wert(); }
EOL
cat > "$T/zwei4.lyx" <<'EOL'
unit zwei4;
fn p(a: int64 = 4): int64 { return a * 2; }
pub fn Wert(a: int64 = 2, b: int64 = 3): int64 { return 100 + a * 10 + b; }
pub fn Innen(): int64 { return Wert(); }
pub fn Privat(): int64 { var f: fn(int64, int64): int64 := Wert; return p() * 1000 + f(1, 1); }
EOL
cat > "$T/drei4.lyx" <<'EOL'
unit drei4;
pub fn Wert(): int64 { return 7; }
EOL
cat > "$T/a.lyx" <<'EOL'
import eins4 as e;
import zwei4 as z;
import std.io;
fn p(x: int64) { PrintStr(IntToStr(x)); PrintStr(" "); }
fn main(): int64 {
  p(e.Wert()); p(z.Wert()); p(e.Wert(5)); p(z.Wert(e.Wert(), 9)); p(e.Innen()); p(z.Innen()); p(z.Privat());
  PrintStr("\n");
  return 0;
}
EOL
cat > "$T/b.lyx" <<'EOL'
import drei4;
import zwei4 as z;
import std.io;
fn p(x: int64) { PrintStr(IntToStr(x)); PrintStr(" "); }
fn main(): int64 {
  p(Wert()); p(z.Wert()); p(z.Innen());
  PrintStr("\n");
  return 0;
}
EOL
sed '1{h;d}; 2{G}' "$T/b.lyx" > "$T/c.lyx"   # Importreihenfolge gedreht
soll_c='7 123 123 '
soll_a='11 123 15 219 11 123 8111 '
soll_b='7 123 123 '
for z in x86_64: arm64:${QEMU_ARM64:-fehlt} riscv64:${QEMU_RISCV64:-fehlt}; do
    ziel=${z%:*}; q=${z#*:}
    [ -n "$q" ] && { command -v $q >/dev/null || { echo "SKIP $ziel: $q fehlt"; continue; }; }
    opt=; [ -n "$q" ] && opt=--target=$ziel
    for f in a b c; do
        (cd "$T" && "$LYXC" --std-path="$ROOT" -I . $opt $f.lyx -o $f.$ziel) > "$T/log" 2>&1 || { nok "$ziel $f Bau" "$(grep -i error "$T/log")"; continue; }
        aus="$($q "$T/$f.$ziel" 2>&1)"; s=soll_$f
        [ "$aus" = "${!s}" ] && ok "$ziel $f" || nok "$ziel $f" "'$aus' statt '${!s}'"
    done
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
