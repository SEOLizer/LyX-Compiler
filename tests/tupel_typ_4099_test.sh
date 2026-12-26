#!/usr/bin/env bash
# tests/tupel_typ_4099_test.sh -- #4099: Namen aus `var a, b := rechts` tragen den
# Typ der Rueckgabe (freie, importierte Funktion, Methode, Tupel-Literal).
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
printf '%s\n' 'unit u.n;' 'pub fn zwei(): (f64, pchar) { return (2.5, "abc"); }' \
  'pub type K = class { pub fn z(): (f64, int64) { return (4.5, 3); } };' > "$TMP/u/n.lyx"
printf '%s\n' 'import u.n;' 'type L = class { pub fn z(): (f64, pchar) { return (1.5, "m"); } };' 'fn main(): int64 {' \
  '  var a, b := zwei(); var x: f64 := a; var s: pchar := b;' \
  '  var l: L := new L(); var c, d := l.z(); var y: f64 := c; var t: pchar := d;' \
  '  var k: K := new K(); var e, f := k.z(); var z: f64 := e; var n: int64 := f;' \
  '  var g, h := (7.5, "lit"); var w: f64 := g; var v: pchar := h;' \
  '  PrintLn((x + y + z + w) as int64); PrintLn(s); PrintLn(t); PrintLn(v); PrintLn(n); return 0; }' > "$TMP/w.lyx"
cd "$TMP" || exit 1
ziele_lauf "$TMP/w.lyx" --std-path="$ROOT"
for z in x86 arm64 riscv64; do eval "o=\$OUT_$z"; o="$(echo $o)"
  [ "$o" = "16 abc m lit 3" ] && pass "$z: Werte" || fail "$z: [$o] $(eval "cat \$TMP/log_$z" | grep -m1 error)"; done
# Gegenseite: ein int64-Element bleibt keiner pchar zuweisbar.
printf '%s\n' 'fn f(): (int64, f64) { return (1, 2.5); }' 'fn main(): int64 { var a, b := f(); var x: f64 := b; var y: pchar := a; return 0; }' > "$TMP/n.lyx"
"$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -o "$TMP/n" > "$TMP/l" 2>&1
[ $? != 0 ] && grep -q "pchar erwartet, int64" "$TMP/l" && ! grep -q "f64 erwartet" "$TMP/l" && pass "int64-Element an pchar abgewiesen, f64-Element angenommen" || fail "Ablehnung: $(grep error "$TMP/l")"
echo "Summary: $FAIL FAIL"; [ $FAIL = 0 ]
