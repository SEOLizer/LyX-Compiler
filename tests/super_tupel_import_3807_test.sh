#!/usr/bin/env bash
# tests/super_tupel_import_3807_test.sh -- #3807: `var a, b := super.M()` mit Tupelrueckgabe,
# die Basisklasse steht in einer IMPORTIERTEN Unit. arm64/riscv64 brachen mit
# "#2080: Rueckgabetyp nicht bestimmbar" ab: _tupelRuf suchte die Elternklasse als
# Deklaration im eigenen Modul statt ueber den Namen in allen Modulen.
# Gemessen wird der Wert auf allen drei Zielen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"; . "$ROOT/tests/lib/qemu.sh"; . "$ROOT/tests/lib/ir_ziele.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
mkdir -p "$TMP/u"
cat > "$TMP/u/ab2.lyx" <<'LYX'
unit u.ab2;
pub type A2 = class {
  pub virtual fn M(): (int64, int64) { return (7, 9); }
};
LYX
cat > "$TMP/k.lyx" <<'LYX'
import u.ab2;
type B = class extends A2 {
  override fn M(): (int64, int64) { var q, g := super.M(); var qa: int64 := q; var ga: int64 := g; PrintLn(qa); PrintLn(ga); return (qa + 1, ga); }
};
fn main(): int64 { var b: B := new B(); var r, s := b.M(); var ra: int64 := r; var sa: int64 := s; PrintLn(ra); PrintLn(sa); return 0; }
LYX
ziele_lauf "$TMP/k.lyx" -I "$TMP"
WANT=$'7\n9\n8\n9'
for z in x86 arm64 riscv64; do
  eval "o=\$OUT_$z"
  if [ "$o" = "$WANT" ]; then pass "$z: super.M() mit Tupel aus importierter Basis"; else fail "$z: erwartet [7 9 8 9], war [$(echo $o)] (Bau-rc $(eval echo \$BRC_$z): $(head -1 $TMP/log_$z))"; fi
done
[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
