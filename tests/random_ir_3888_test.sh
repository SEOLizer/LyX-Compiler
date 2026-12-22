#!/usr/bin/env bash
# tests/random_ir_3888_test.sh -- #3888: Random()/RandomSeed() auf den IR-Zielen
# arm64, riscv64 (qemu) und windows-arm64 (nur Uebersetzung). Gemessen wird die
# FOLGE: bei Seed 5 die ersten fuenf Werte (xorshift64 13/7/17, unabhaengig in
# Python nachgerechnet), wie x86-64. Vorher: "Builtin-ID 5 (RandomSeed) wird nicht
# behandelt".
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cat > "$TMP/r.lyx" <<'LYX'
fn five(): int64 {
  var i: int64 := 0;
  while i < 5 { PrintInt(Random()); PrintStr(" "c); i := i + 1; }
  return 0;
}
fn main(): int64 {
  RandomSeed(5); five(); PrintStr("| "c);
  RandomSeed(7); PrintInt(Random()); PrintStr(" | "c);
  RandomSeed(0); PrintInt(Random()); PrintStr(" "c);
  RandomSeed(1); PrintInt(Random()); PrintStr(" | "c);
  var a: int64 := Random(); var b: int64 := Random();
  if a != b { PrintStr("diff"c); } else { PrintStr("SAME"c); }
  return 0;
}
LYX
want="5411348805 5764964994168997191 -619923782225955315 150502570160152737 -2672516822450719968 | 7575888327 | 1082269761 1082269761 | diff"
for t in x86 arm64 riscv; do
  case $t in x86) tg=""; run="";; arm64) tg="--target=arm64"; run="$QEMU_ARM64";; riscv) tg="--target=riscv64"; run="$QEMU_RISCV64";; esac
  if [ $t != x86 ] && [ -z "$run" ]; then echo "FAIL $t: qemu fehlt -- NICHT gemessen"; FAIL=1; continue; fi
  "$LYXC" "$TMP/r.lyx" $tg -o "$TMP/r_$t" >/dev/null 2>&1 || { echo "FAIL $t: uebersetzt nicht"; FAIL=1; continue; }
  got="$($run "$TMP/r_$t" 2>&1)"
  if [ "$got" = "$want" ]; then echo "PASS $t"; else echo "FAIL $t: '$got' (erwartet '$want')"; FAIL=1; fi
done
# Windows-ARM64: nur Erzeugnis (kein Lauf moeglich); der Zweig uebersetzt alle Funktionen von std.math.
if "$LYXC" "$TMP/r.lyx" --target=windows-arm64 -o "$TMP/r_w.exe" >/dev/null 2>&1; then echo "PASS windows-arm64 Random"; else echo "FAIL windows-arm64 Random"; FAIL=1; fi
printf 'import std.math;\nfn main(): int64 { return 0; }\n' > "$TMP/m.lyx"
if "$LYXC" "$TMP/m.lyx" --target=windows-arm64 -o "$TMP/m.exe" >/dev/null 2>&1; then echo "PASS windows-arm64 std.math"; else echo "FAIL windows-arm64 std.math"; FAIL=1; fi
exit $FAIL
