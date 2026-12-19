#!/usr/bin/env bash
# tests/lyu_vorlage_privat_3420_test.sh — #3420 (3): eine Typvorlage, die private
# Namen ihrer eigenen Unit nennt, laeuft aus der .lyu.
#
# Die Vorlage wird erst beim Verbraucher zu Code und sucht ihre Namen dort. Vorher
# trug die .lyu die privaten Namen nicht: "sema error: undefined function 'geheim'".
# Gemessen am Wert (x86_64, arm64, riscv64 unter qemu), gleich dem Lauf aus der
# Quelle. Gegenseite: ein privater Name, den KEINE Vorlage nennt, bleibt
# unsichtbar -- ein Verbraucher, der ihn ruft, scheitert weiter.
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

mkdir -p "$TMP/u"
cat > "$TMP/u/vl.lyx" <<'LYX'
unit vl;
fn geheim(x: int64): int64 { return x * 3 + 1; }
fn versteckt(x: int64): int64 { return x + 5000; }
con OFF: int64 := 100;
pub type Box<T> = class {
  v: T;
  pub fn Put(a: T): int64 { self.v := a; return geheim(1) + OFF; }
  pub fn Get(): T { return self.v; }
};
pub fn dummy(): int64 { return versteckt(0); }
LYX
cat > "$TMP/p.lyx" <<'LYX'
import vl;
fn main(): int64 {
  var b: Box<int64> := new Box<int64>();
  var r: int64 := b.Put(7);
  PrintLn(StrFromInt(r));
  PrintLn(StrFromInt(b.Get()));
  return 0;
}
LYX
# d.lyx: direkter Aufruf des privaten Namens aus dem Hauptprogramm -- der Rueckfall
# gilt nur im Rumpf einer Vorlagenklasse, also bleibt auch dieser Aufruf ein Fehler.
cat > "$TMP/d.lyx" <<'LYX'
import vl;
fn main(): int64 {
  PrintLn(StrFromInt(geheim(1)));
  return 0;
}
LYX
cat > "$TMP/n.lyx" <<'LYX'
import vl;
fn main(): int64 {
  PrintLn(StrFromInt(versteckt(1)));
  return 0;
}
LYX
SOLL="104|7|"

for t in linux arm64 riscv; do
  case $t in linux) tg=""; run=();; arm64) tg="--target=arm64"; run=("$QEMU_ARM64");; riscv) tg="--target=riscv64"; run=("$QEMU_RISCV64");; esac
  T="$TMP/$t"; mkdir -p "$T"
  cp "$TMP/u/vl.lyx" "$TMP/p.lyx" "$TMP/n.lyx" "$TMP/d.lyx" "$T/"
  if ! "$LYXC" --std-path="$ROOT" $tg --with-objcode --compile-unit "$TMP/u/vl.lyx" -o "$T/vl.lyu" >"$T/b.log" 2>&1; then
    nok "[$t] .lyu-Bau scheitert: $(grep -h -m1 -i error "$T/b.log")"; continue
  fi
  # .lyu ohne Quelle: eigenes Verzeichnis, nur die .lyu liegt neben dem Programm.
  mkdir -p "$T/l"; cp "$T/vl.lyu" "$T/p.lyx" "$T/n.lyx" "$T/l/"
  if ! ( cd "$T/l" && "$LYXC" --std-path="$ROOT" $tg p.lyx -o "$T/l/lyu.bin" ) >"$T/lyu.log" 2>&1; then
    nok "[$t] Programm gegen .lyu uebersetzt nicht: $(grep -m1 -iE 'error' "$T/lyu.log")"; continue
  fi
  ( cd "$T" && "$LYXC" --std-path="$ROOT" $tg p.lyx -o "$T/src.bin" ) >"$T/src.log" 2>&1
  aus="$("${run[@]}" "$T/l/lyu.bin" 2>/dev/null | tr '\n' '|')"
  ref="$("${run[@]}" "$T/src.bin" 2>/dev/null | tr '\n' '|')"
  if [ "$aus" = "$SOLL" ] && [ "$ref" = "$SOLL" ]; then ok "[$t] aus .lyu: [$aus] (= Quelle)"
  else nok "[$t] aus .lyu [$aus], aus Quelle [$ref], Soll [$SOLL]"; fi
  if ( cd "$T/l" && "$LYXC" --std-path="$ROOT" $tg n.lyx -o "$T/l/n.bin" ) >"$T/n.log" 2>&1; then
    nok "[$t] ungenannter privater Name ist aus der .lyu sichtbar"
  else ok "[$t] ungenannter privater Name bleibt unsichtbar"; fi
  if ( cd "$T/l" && "$LYXC" --std-path="$ROOT" $tg d.lyx -o "$T/l/d.bin" ) >"$T/d.log" 2>&1; then
    nok "[$t] direkter Aufruf des privaten Namens aus main uebersetzt"
  else ok "[$t] direkter Aufruf des privaten Namens aus main bleibt Fehler"; fi
done

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
