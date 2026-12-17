#!/usr/bin/env bash
# tests/lyu_vorlage_typ_privat_3431_test.sh — #3431 (3): eine Typvorlage, die einen
# PRIVATEN TYP ihrer Unit nennt (Struct), laeuft aus der .lyu. Vorher scheiterte der
# Verbraucher ohne Quelle mit "unknown type in var decl 'Geheim'": die .lyu trug den
# Typ nicht. Gemessen am Wert (x86_64, arm64 und riscv64 unter qemu), gleich dem
# Lauf aus der Quelle. Gegenseite: ein privater Typ, den KEINE Vorlage nennt, bleibt
# unsichtbar -- ein Verbraucher, der ihn benutzt, scheitert weiter.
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
cat > "$TMP/u/vt.lyx" <<'LYX'
unit vt;
type Geheim = struct { a: int64; b: int64; };
type Verborgen = struct { z: int64; };
pub type Box<T> = class {
  v: T;
  pub fn Make(x: int64): int64 { var g: Geheim; g.a := x; g.b := x * 2; return g.a * 1000 + g.b; }
  pub fn Get(): T { return self.v; }
};
pub fn dummy(): int64 { var h: Verborgen; h.z := 1; return h.z; }
LYX
cat > "$TMP/p.lyx" <<'LYX'
import vt;
fn main(): int64 {
  var b: Box<int64> := new Box<int64>();
  PrintLn(StrFromInt(b.Make(7)));
  return 0;
}
LYX
cat > "$TMP/n.lyx" <<'LYX'
import vt;
fn main(): int64 {
  var h: Verborgen;
  h.z := 2;
  PrintLn(StrFromInt(h.z));
  return 0;
}
LYX
SOLL="7014|"

for t in linux arm64 riscv; do
  case $t in linux) tg=""; run=();; arm64) tg="--target=arm64"; run=("$QEMU_ARM64");; riscv) tg="--target=riscv64"; run=("$QEMU_RISCV64");; esac
  T="$TMP/$t"; mkdir -p "$T"
  cp "$TMP/u/vt.lyx" "$TMP/p.lyx" "$TMP/n.lyx" "$T/"
  if ! "$LYXC" --std-path="$ROOT" $tg --with-objcode --compile-unit "$TMP/u/vt.lyx" -o "$T/vt.lyu" >"$T/b.log" 2>&1; then
    nok "[$t] .lyu-Bau scheitert: $(grep -h -m1 -i error "$T/b.log")"; continue
  fi
  mkdir -p "$T/l"; cp "$T/vt.lyu" "$T/p.lyx" "$T/n.lyx" "$T/l/"
  if ! ( cd "$T/l" && "$LYXC" --std-path="$ROOT" $tg p.lyx -o "$T/l/lyu.bin" ) >"$T/lyu.log" 2>&1; then
    nok "[$t] Programm gegen .lyu uebersetzt nicht: $(grep -m1 -iE 'error' "$T/lyu.log")"; continue
  fi
  ( cd "$T" && "$LYXC" --std-path="$ROOT" $tg p.lyx -o "$T/src.bin" ) >"$T/src.log" 2>&1
  aus="$("${run[@]}" "$T/l/lyu.bin" 2>/dev/null | tr '\n' '|')"
  ref="$("${run[@]}" "$T/src.bin" 2>/dev/null | tr '\n' '|')"
  if [ "$aus" = "$SOLL" ] && [ "$ref" = "$SOLL" ]; then ok "[$t] privater Typ der Vorlage aus .lyu: [$aus] (= Quelle)"
  else nok "[$t] aus .lyu [$aus], aus Quelle [$ref], Soll [$SOLL]"; fi
  if ( cd "$T/l" && "$LYXC" --std-path="$ROOT" $tg n.lyx -o "$T/l/n.bin" ) >"$T/n.log" 2>&1; then
    nok "[$t] ungenannter privater Typ ist aus der .lyu sichtbar"
  else ok "[$t] ungenannter privater Typ bleibt unsichtbar"; fi
done

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
