#!/usr/bin/env bash
# tests/uint64_feld_3836_test.sh -- #3836: uint64 in Strukturfeld, Feldelement, Array-
# element und Aufrufergebnis rechnet vorzeichenlos (Division, Modulo,
# Shift, Vergleich) -- x86-64, arm64, riscv64. Vorher: s.d / 2 ergab 0.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cat > "$TMP/u.lyx" <<'LYX'
type S = struct { d: uint64; a: uint64[2]; n: int64; };
fn gv(): uint64 { return 0 - 1; }
var G: S;
fn main(): int64 {
  var s: S; s.d := 0 - 1; s.a[1] := 0 - 1; s.n := 0 - 1;
  var arr: uint64[2]; arr[0] := 0 - 1;
  PrintInt(s.d / 2); PrintStr(" "c);
  PrintInt(s.d % 10); PrintStr(" "c);
  PrintInt(s.d >> 1); PrintStr(" "c);
  if s.d > 5 { PrintStr("gt "c); } else { PrintStr("LE "c); }
  PrintInt(s.a[1] / 2); PrintStr(" "c);
  PrintInt(arr[0] / 2); PrintStr(" "c);
  PrintInt(gv() / 2); PrintStr(" "c);
  var u: uint64 := 0 - 1;
  PrintInt((u + 0) / 2); PrintStr(" "c);   // Rechenausdruck bleibt vorzeichenbehaftet (#3467): -1 / 2 = 0
  G.d := 0 - 1; PrintInt(G.d / 2); PrintStr(" "c);
  PrintInt(s.n / 2);   // Gegenprobe: int64-Feld bleibt vorzeichenbehaftet (-1 / 2 = 0)
  return 0;
}
LYX
M=9223372036854775807
want="$M 5 $M gt $M $M $M 0 $M 0"
for t in x86 arm64 riscv; do
  case $t in x86) tg=""; run="";; arm64) tg="--target=arm64"; run="$QEMU_ARM64";; riscv) tg="--target=riscv64"; run="$QEMU_RISCV64";; esac
  if [ $t != x86 ] && [ -z "$run" ]; then echo "FAIL $t: qemu fehlt -- NICHT gemessen"; FAIL=1; continue; fi
  "$LYXC" "$TMP/u.lyx" $tg -o "$TMP/u_$t" >/dev/null 2>&1 || { echo "FAIL $t: uebersetzt nicht"; FAIL=1; continue; }
  got="$($run "$TMP/u_$t" 2>&1)"
  if [ "$got" = "$want" ]; then echo "PASS $t"; else echo "FAIL $t: '$got' (erwartet '$want')"; FAIL=1; fi
done
exit $FAIL
