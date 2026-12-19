#!/usr/bin/env bash
# tests/alias_f64_3606_test.sh -- #3606: Rueckgabetyp von `alias.F()` ist bekannt.
# Vorher las x86 und arm64 einen f64-Rueckgabewert aus einer importierten Unit als
# Ganzzahl (`alias.F() as int64` gab das Bitmuster aus; arm64 nur im Cast-Pfad).
# Gemessen wird der WERT auf allen Zielen, beide Seiten: f64 wird umgerechnet,
# int64 bleibt ganzzahlig (nicht umgewandelt).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0

# Eigener Suchpfad: die Unit liegt als tests/alias3606/fl.lyx unter $TMP.
mkdir -p "$TMP/tests/alias3606"
cat > "$TMP/tests/alias3606/fl.lyx" <<'LYX'
unit tests.alias3606.fl;
pub fn half(a: f64): f64 { return a / 2.0; }
pub fn two(): f64 { return 2.5; }
pub fn nicht(): int64 { return 7; }
LYX

cat > "$TMP/a.lyx" <<'LYX'
unit main;
import tests.alias3606.fl as fl;
fn main(): int64 {
  var x: f64 := fl.half(5.0);
  PrintInt(x as int64); PrintStr(" ");
  PrintInt(fl.two() as int64); PrintStr(" ");
  var z: f64 := fl.two() * 2.0;
  PrintInt(z as int64); PrintStr(" ");
  PrintInt(fl.nicht() as int64);
  return 0;
}
LYX
ERW="2 2 5 7"

PASS=0; FAIL=0
for z in x86 arm64 riscv; do
  opt=""; q=""
  [ "$z" = arm64 ] && { opt="--target=arm64"; q="$QEMU_ARM64"; }
  [ "$z" = riscv ] && { opt="--target=riscv"; q="$QEMU_RISCV64"; }
  [ "$z" != x86 ] && [ -z "$q" ] && { echo "HINWEIS: Emulator fuer $z fehlt"; continue; }
  if ! (cd "$TMP" && timeout 200 "$LYXC" --std-path="$TMP" $opt "$TMP/a.lyx" -o "$TMP/a.$z" >"$TMP/$z.log" 2>&1); then
    echo "FAIL $z: uebersetzt nicht: $(grep -m1 -iE 'error|lyxc:' "$TMP/$z.log")"; FAIL=$((FAIL+1)); continue
  fi
  got=$( cd "$TMP" && timeout 60 $q "$TMP/a.$z" 2>&1 | tr '\n' ' ' ); got="${got% }"
  if [ "$got" = "$ERW" ]; then echo "PASS $z: $got"; PASS=$((PASS+1)); else echo "FAIL $z: '$got' erwartet '$ERW'"; FAIL=$((FAIL+1)); fi
done
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
