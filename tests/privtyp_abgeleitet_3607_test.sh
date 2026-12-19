#!/usr/bin/env bash
# tests/privtyp_abgeleitet_3607_test.sh -- #3607: private abgeleitete Klasse OHNE eigene
# Methoden wird beim Import umbenannt, wenn ihr Name schon vergeben ist.
#
# Vorher (x86-64): `Box extends Base` ohne Methoden blieb "Box" in beiden Units; `b.M()`
# rief die Basis der ERSTEN Unit, gemessen 22 statt 122. arm64/riscv waren richtig.
# Gemessen wird der WERT: beide Seiten, also dass die Basis der zweiten Unit gilt (122)
# und dass die erste Unit weiter ihre eigene behaelt (11). Die Gegenprobe ohne Kollision
# (zwei Klassen gleichen Namens mit verschiedenen Feldern) muss unveraendert bleiben.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0

cat > "$TMP/da.lyx" <<'LYX'
type Base = class { v: int64; pub fn M(): int64 { return self.v; } };
type Box = class extends Base { };
pub fn WertA(): int64 { var b: Box := new Box(); b.v := 11; return b.M(); }
LYX
cat > "$TMP/db.lyx" <<'LYX'
type Base = class { v: int64; pub fn M(): int64 { return self.v + 100; } };
type Box = class extends Base { };
pub fn WertB(): int64 { var b: Box := new Box(); b.v := 22; return b.M(); }
LYX
cat > "$TMP/pk.lyx" <<'LYX'
import da;
import db;
fn main(): int64 { PrintLn(StrFromInt(WertA())); PrintLn(StrFromInt(WertB())); return 0; }
LYX
# Gegenprobe: gleicher Name, ohne Vererbung, verschiedene Felder je Unit.
cat > "$TMP/ca.lyx" <<'LYX'
type Box = class { a: int64; };
pub fn WertC(): int64 { var x: Box := new Box(); x.a := 7; return x.a; }
LYX
cat > "$TMP/cb.lyx" <<'LYX'
type Box = class { p: int64; q: int64; };
pub fn WertD(): int64 { var x: Box := new Box(); x.p := 3; x.q := 4; return x.p * 10 + x.q; }
LYX
cat > "$TMP/pg.lyx" <<'LYX'
import ca;
import cb;
fn main(): int64 { PrintLn(StrFromInt(WertC())); PrintLn(StrFromInt(WertD())); return 0; }
LYX
ERW_K="11 122"
ERW_G="7 34"

PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

for z in x86 arm64 riscv; do
  opt=""; q=""
  [ "$z" = arm64 ] && { opt="--target=arm64"; q="$QEMU_ARM64"; }
  [ "$z" = riscv ] && { opt="--target=riscv"; q="$QEMU_RISCV64"; }
  [ "$z" != x86 ] && [ -z "$q" ] && { echo "HINWEIS: Emulator fuer $z fehlt"; continue; }
  D="$TMP/$z"; mkdir -p "$D"; cp "$TMP"/*.lyx "$D/"
  if (cd "$D" && timeout 200 "$LYXC" --std-path="$ROOT" $opt pk.lyx -o pk >log.k 2>&1); then
    got=$( cd "$D" && timeout 60 $q ./pk 2>&1 | tr '\n' ' '); got="${got% }"
    [ "$got" = "$ERW_K" ] && ok "$z abgeleitet: $got" || no "$z abgeleitet" "'$got' erwartet '$ERW_K'"
  else
    no "$z abgeleitet" "uebersetzt nicht: $(grep -m1 -i 'error' "$D/log.k")"
  fi
  if (cd "$D" && timeout 200 "$LYXC" --std-path="$ROOT" $opt pg.lyx -o pg >log.g 2>&1); then
    got=$( cd "$D" && timeout 60 $q ./pg 2>&1 | tr '\n' ' '); got="${got% }"
    [ "$got" = "$ERW_G" ] && ok "$z ohne Vererbung: $got" || no "$z ohne Vererbung" "'$got' erwartet '$ERW_G'"
  else
    no "$z ohne Vererbung" "uebersetzt nicht: $(grep -m1 -i 'error' "$D/log.g")"
  fi
done
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
