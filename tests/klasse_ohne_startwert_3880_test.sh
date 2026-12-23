#!/usr/bin/env bash
# #3880: `var k: K;` (methodenlose Klasse) war auf x86-64 ein Objekt, auf den
# IR-Zielen null (Absturz beim ersten Feldzugriff). Gemessen wird der WERT auf
# allen Zielen; Gegenseite: `K?`, globale Variable und Klassenfeld bleiben null.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$(dirname "$0")/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0

cat >"$TMP/u.lyx" <<'EOF'
unit u;
pub type U = class { a: int64; b: int64; };
EOF
cat >"$TMP/m.lyx" <<'EOF'
import u;
type K = class { wert: int64; };
type V = class { a: int64; };
type W = class extends V { b: int64; };
var g: K;
type H = class { k: K; };
fn dirty(): int64 { var a: int64[8]; var i: int64 := 0; while (i < 8) { a[i] := 77; i := i + 1; } return a[0]; }
fn mk(n: int64): K { var k: K; k.wert := n; return k; }
fn nul(o: K?): int64 { if (o == null) { return 1; } return 0; }
fn main(): int64 {
  dirty();
  var k: K; var j: K; var q: K?; var w: W; var x: U; var h: H := new H();
  PrintInt(nul(k)); PrintInt(nul(q)); PrintInt(nul(g)); PrintInt(nul(h.k));
  PrintInt(k.wert + w.a + w.b + x.a + x.b);
  k.wert := 3; j.wert := 4; w.a := 5; w.b := 6; x.b := 7;
  PrintStr(" "); PrintInt(k.wert * 10000 + j.wert * 1000 + w.a * 100 + w.b * 10 + x.b);
  var i: int64 := 0;
  while (i < 3) { var t: K; PrintStr(" "); PrintInt(t.wert); t.wert := 9; i := i + 1; }
  var m1: K := mk(11); var m2: K := mk(22);
  PrintStr(" "); PrintInt(m1.wert * 100 + m2.wert);
  return 0;
}
EOF
SOLL="0111"'0 34567 0 0 0 1122'

lauf() { # ziel, runner
  if ! "$LYXC" "$TMP/m.lyx" --std-path="$ROOT" -I "$TMP" --target="$1" -o "$TMP/m_$1" >"$TMP/log" 2>&1; then
    echo "FAIL $1: uebersetzt nicht: $(grep -i error "$TMP/log" | head -1)"; FAIL=1; return; fi
  out=$(cd "$TMP" && $2 "$TMP/m_$1" 2>&1); rc=$?
  if [ $rc = 0 ] && [ "$out" = "$SOLL" ]; then echo "PASS $1"; else echo "FAIL $1: rc=$rc '$out' (Soll '$SOLL')"; FAIL=1; fi
}
lauf x86_64 ""
if [ -n "$QEMU_ARM64" ]; then lauf arm64 "$QEMU_ARM64"; else echo "SKIP arm64"; fi
if [ -n "$QEMU_RISCV64" ]; then lauf riscv64 "$QEMU_RISCV64"; else echo "SKIP riscv64"; fi
exit $FAIL
