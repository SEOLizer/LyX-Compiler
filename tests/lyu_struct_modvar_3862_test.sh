#!/usr/bin/env bash
# tests/lyu_struct_modvar_3862_test.sh -- #3862: eine Struct-Modulvariable (`var G: P;`)
# in einer Unit im x86-Objektabbild der .lyu. Vorher SIGSEGV (rc 139): der Block stand
# im Abbild, der Slot gehoert dem Wirt und blieb 0. Gemessen wird AUSGEFUEHRT gegen
# einen reinen .lyu-Baum, mit der Quelle als Gegenprobe; der Wert muss ueber mehrere
# Aufrufe erhalten bleiben (Schreiben UND Lesen), zwei Variablen duerfen sich nicht
# ueberlappen.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
FAIL=0
mkdir -p "$T/src/mi" "$T/lyu/mi" "$T/leer"
cat > "$T/src/mi/s.lyx" <<'LYX'
unit mi.s;
type P = struct { x: int64; y: int64; z: int64; };
var G: P;
var H: P;
pub fn SetzeG(a: int64, b: int64): int64 { G.x := a; G.y := b; G.z := a + b; return 0; }
pub fn SetzeH(a: int64): int64 { H.x := a; H.y := a * 2; H.z := a * 3; return 0; }
pub fn LiesG(): int64 { return G.x * 10000 + G.y * 100 + G.z; }
pub fn LiesH(): int64 { return H.x * 10000 + H.y * 100 + H.z; }
LYX
"$LYXC" --std-path="$T/src" --with-objcode --compile-unit "$T/src/mi/s.lyx" -o "$T/lyu/mi/s.lyu" > "$T/bau.log" 2>&1 \
  || { echo "FAIL Unit nicht uebersetzbar: $(grep -i error "$T/bau.log" | head -1)"; exit 1; }
cat > "$T/p.lyx" <<'LYX'
import mi.s;
fn main(): int64 {
  SetzeG(3, 4); SetzeH(2);
  PrintInt(LiesG()); PrintStr(" "c); PrintInt(LiesH());
  SetzeG(1, 1);
  PrintStr(" "c); PrintInt(LiesG()); PrintStr(" "c); PrintInt(LiesH());
  return 0;
}
LYX
want="30407 20406 10102 20406"
( cd "$T/leer" && "$LYXC" --std-path="$T/lyu" -I"$T/lyu" "$T/p.lyx" -o "$T/p" ) > "$T/p.log" 2>&1 \
  || { echo "FAIL .lyu: Binden scheitert: $(grep -i error "$T/p.log" | head -1)"; FAIL=1; }
got="$("$T/p" 2>&1)"; rc=$?
if [ "$got" = "$want" ]; then echo "PASS .lyu: '$got'"; else echo "FAIL .lyu: '$got' rc=$rc (erwartet '$want')"; FAIL=1; fi
( cd "$T/leer" && "$LYXC" --std-path="$T/src" "$T/p.lyx" -o "$T/q" ) > "$T/q.log" 2>&1
got="$("$T/q" 2>&1)"
if [ "$got" = "$want" ]; then echo "PASS Quelle (Gegenprobe): '$got'"; else echo "FAIL Quelle: '$got'"; FAIL=1; fi
exit $FAIL
