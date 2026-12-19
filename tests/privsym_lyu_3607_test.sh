#!/usr/bin/env bash
# tests/privsym_lyu_3607_test.sh -- #3607 (Rest): private Namen einer .lyu sind keine
# oeffentliche Schnittstelle. Eine private Klasse MIT Methoden und eine private Funktion
# einer Unit tragen beim --compile-unit eine Unit-Marke; ein gleichnamiges Gegenstueck in
# der Wurzel oder einer anderen Unit bindet nicht mehr an sie.
# Vorher (x86-64): `r.M()` rief die Methode der .lyu-Klasse (111 122); arm64/riscv64
# "211 222". Gemessen wird der WERT auf allen drei Zielen, drei Varianten:
#   A: .lyu + Wurzel-Klasse gleichen Namens, B: .lyu + Quell-Unit, C: zwei .lyu.
# Dazu eine private Funktion gleichen Namens in der Wurzel (Gegenprobe).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
mkdir -p "$TMP/src" "$TMP/ysrc" "$TMP/leer"

cat > "$TMP/src/bx.lyx" <<'LYX'
unit bx;
type Box = class { v: int64; pub fn M(): int64 { return self.v + 100; } };
pub fn WertA(): int64 { var b: Box := new Box(); b.v := 11; return b.M(); }
LYX
cat > "$TMP/src/by.lyx" <<'LYX'
unit by;
type Box = class { v: int64; pub fn M(): int64 { return self.v + 300; } };
pub fn WertB(): int64 { var b: Box := new Box(); b.v := 33; return b.M(); }
LYX
cat > "$TMP/src/pf.lyx" <<'LYX'
unit pf;
fn hilf(): int64 { return 5; }
pub fn Wert(): int64 { return hilf() + 1; }
LYX
cp "$TMP/src/by.lyx" "$TMP/ysrc/by.lyx"

# A: Wurzel mit eigener Box (v + 200), beide Units als .lyu.
cat > "$TMP/a.lyx" <<'LYX'
import bx;
import by;
type Box = class { v: int64; pub fn M(): int64 { return self.v + 200; } };
fn main(): int64 {
  PrintLn(StrFromInt(WertA())); PrintLn(StrFromInt(WertB()));
  var r: Box := new Box(); r.v := 22; PrintLn(StrFromInt(r.M()));
  return 0;
}
LYX
# C: keine Wurzel-Box, zwei .lyu.
cat > "$TMP/c.lyx" <<'LYX'
import bx;
import by;
fn main(): int64 { PrintLn(StrFromInt(WertA())); PrintLn(StrFromInt(WertB())); return 0; }
LYX
# F: private Funktion `hilf` der Wurzel neben der der .lyu.
cat > "$TMP/f.lyx" <<'LYX'
import pf;
fn hilf(): int64 { return 70; }
fn main(): int64 { PrintLn(StrFromInt(Wert())); PrintLn(StrFromInt(hilf())); return 0; }
LYX

PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

ERW_A="111 333 222"
ERW_C="111 333"
ERW_F="6 70"

for z in x86 arm64 riscv; do
  opt=""; q=""
  [ "$z" = arm64 ] && { opt="--target=arm64"; q="$QEMU_ARM64"; }
  [ "$z" = riscv ] && { opt="--target=riscv"; q="$QEMU_RISCV64"; }
  [ "$z" != x86 ] && [ -z "$q" ] && { echo "HINWEIS: Emulator fuer $z fehlt"; continue; }
  D="$TMP/$z"; mkdir -p "$D/lyu_bx" "$D/lyu_by" "$D/lyu_pf"
  ( cd "$D" && "$LYXC" --std-path="$TMP/src" $opt --compile-unit --with-objcode "$TMP/src/bx.lyx" -o "$D/lyu_bx/bx.lyu" ) >"$D/cu_bx.log" 2>&1
  ( cd "$D" && "$LYXC" --std-path="$TMP/src" $opt --compile-unit --with-objcode "$TMP/src/by.lyx" -o "$D/lyu_by/by.lyu" ) >"$D/cu_by.log" 2>&1
  ( cd "$D" && "$LYXC" --std-path="$TMP/src" $opt --compile-unit --with-objcode "$TMP/src/pf.lyx" -o "$D/lyu_pf/pf.lyu" ) >"$D/cu_pf.log" 2>&1
  run() { # name, erwartet, args...
    local name="$1" erw="$2"; shift 2
    if (cd "$D" && timeout 200 "$LYXC" "$@" $opt -o "$D/$name" >"$D/$name.log" 2>&1); then
      got=$( cd "$D" && timeout 60 $q "$D/$name" 2>&1 | tr '\n' ' ' ); got="${got% }"
      [ "$got" = "$erw" ] && ok "$z $name: $got" || no "$z $name" "'$got' erwartet '$erw'"
    else
      no "$z $name" "uebersetzt nicht: $(grep -m1 -iE 'error' "$D/$name.log")"
    fi
  }
  run A "$ERW_A" -I "$D/lyu_bx" -I "$D/lyu_by" --std-path="$TMP/leer" "$TMP/a.lyx"
  run C "$ERW_C" -I "$D/lyu_bx" -I "$D/lyu_by" --std-path="$TMP/leer" "$TMP/c.lyx"
  run F "$ERW_F" -I "$D/lyu_pf" --std-path="$TMP/leer" "$TMP/f.lyx"
  # B: bx als .lyu, by als Quell-Unit (eigener Suchpfad nur mit by.lyx).
  run B "$ERW_C" -I "$D/lyu_bx" --std-path="$TMP/ysrc" "$TMP/c.lyx"
done

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
