#!/usr/bin/env bash
# tests/typ_verdeckt_4138_test.sh -- #4138: ein Parameter, eine lokale oder eine
# Modulvariable, die wie ein Typ heisst, verdeckt den Typ in Typposition nicht.
# Gemessen wird der WERT (int8 kuerzt, f64 wandelt): dass der Cast nur angenommen
# wird, belegte noch nicht, dass der Codegen den Typ meint.
# Gegenseite: ein unbekannter Name und eine blosse Variable bleiben kein Typ.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
cd "$TMP" || exit 1

cat > m.lyx <<'LYX'
unit main;
type Zahl = f64;
type Kurz = int8;
var Kurz2: int64 := 0;
type Kurz2 = int8;
fn f(Zahl: int64): f64 { return Zahl as Zahl; }
fn g(Kurz: int64): int64 { return Kurz as Kurz; }
fn h(n: int64): int64 { var Kurz: int64 := n; var z: Kurz := Kurz as Kurz; return z; }
fn m(n: int64): int64 { return n as Kurz2; }
fn main(): int64 {
  PrintFloat(f(7)); PrintStr(" "); PrintInt(g(130)); PrintStr(" "); PrintInt(h(131)); PrintStr(" "); PrintInt(m(132)); PrintLn("");
  return 0;
}
LYX
for t in x86_64 arm64 riscv64; do
  q=""; z=""
  [ $t = arm64 ] && { q="${QEMU_ARM64:-qemu-fehlt}"; z=--target=arm64; }
  [ $t = riscv64 ] && { q="${QEMU_RISCV64:-qemu-fehlt}"; z=--target=riscv64; }
  [ -z "$q" ] || command -v "$q" >/dev/null || { echo "SKIP $t: qemu fehlt"; continue; }
  "$LYXC" m.lyx --std-path="$ROOT" $z -o m_$t >log 2>&1 || { fail "$t uebersetzt nicht: $(grep -m2 -i error log)"; continue; }
  ist="$(ulimit -c 0; timeout 20 $q ./m_$t)"
  [ "$ist" = "7.000000 -126 -125 -124" ] || fail "$t: '$ist'"
done

for q in 'x as gibtsnicht' 'x as y'; do
  printf 'unit main;\nfn f(x: int64, y: int64): int64 { return %s; }\nfn main(): int64 { return 0; }\n' "$q" > a.lyx
  if "$LYXC" a.lyx --std-path="$ROOT" -o a >log 2>&1; then fail "angenommen: $q"
  elif ! grep -q "unknown type in cast" log; then fail "$q: $(grep -m2 -i error log)"; fi
done

[ $FAIL = 0 ] && echo "PASS typ_verdeckt_4138"
exit $FAIL
