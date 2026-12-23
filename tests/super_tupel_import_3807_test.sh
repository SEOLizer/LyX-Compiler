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
# #3894: q/g ohne Zwischenvariable ausgeben; Struct im Tupel (q.x) aus
# importierter Basis, importierter Methode und importierter Funktion.
cat > "$TMP/u/ab3.lyx" <<'LYX'
unit u.ab3;
pub type P = struct { x: int64; y: int64; };
pub type A3 = class {
  pub virtual fn M(): (int64, int64) { return (7, 9); }
  pub virtual fn S(): (P, f64) { var p: P; p.x := 41; p.y := 42; return (p, 2.5); }
};
pub fn frei(): (P, int64) { var p: P; p.x := 3; p.y := 4; return (p, 5); }
LYX
cat > "$TMP/m.lyx" <<'LYX'
import u.ab3;
type B = class extends A3 {
  override fn M(): (int64, int64) { var q, g := super.M(); PrintLn(q); PrintLn(g); return (q, g); }
  override fn S(): (P, f64) { var p, f := super.S(); PrintLn(p.x); PrintLn(f); return (p, f); }
};
fn main(): int64 {
  var b: B := new B(); var r, s := b.M(); PrintLn(r); PrintLn(s);
  var t, u := b.S(); PrintLn(t.y); PrintLn(u);
  var a: A3 := new A3(); var v, w := a.S(); PrintLn(v.x);
  var c, d := frei(); PrintLn(c.y); var e: int64 := c.x + d; PrintLn(e);
  return 0;
}
LYX
ziele_lauf "$TMP/m.lyx" -I "$TMP"
WANT=$'7\n9\n7\n9\n41\n2.500000\n42\n2.500000\n41\n4\n8'
for z in x86 arm64 riscv64; do
  eval "o=\$OUT_$z"
  if [ "$o" = "$WANT" ]; then pass "$z: Tupelelemente aus anderer Unit haben Typen (#3894)"; else fail "$z (#3894): war [$(echo $o)] (Bau-rc $(eval echo \$BRC_$z): $(head -3 $TMP/log_$z))"; fi
done
# #3894: ein Struct als Tupel-Element darf nach der Rueckkehr nicht auf den
# Rahmen der Funktion zeigen (x86: PrintLn(f64) davor ueberschrieb es), auch
# nicht als zweites Element.
cat > "$TMP/s.lyx" <<'LYX'
type P = struct { x: int64; y: int64; };
fn zwei(): (P, P) { var a: P; var b: P; a.y := 11; b.y := 22; return (a, b); }
fn hinten(): (int64, P) { var p: P; p.y := 33; return (1, p); }
fn main(): int64 {
  var a, b := zwei(); var n, p := hinten();
  var w: f64 := 2.5; PrintLn(w);
  var u: int64 := a.y; var v: int64 := b.y; var z: int64 := p.y;
  PrintLn(u); PrintLn(v); PrintLn(z); return 0;
}
LYX
ziele_lauf "$TMP/s.lyx"
WANT=$'2.500000\n11\n22\n33'
for z in x86 arm64 riscv64; do
  eval "o=\$OUT_$z"
  if [ "$o" = "$WANT" ]; then pass "$z: Struct im Tupel ueberlebt die Rueckkehr (#3894)"; else fail "$z Struct im Tupel: war [$(echo $o)]"; fi
done
# #3894: die Kopie trifft nur Wert-Structs -- ein Struct aus einem AUFRUF
# ueberlebt ebenso, ein ^P behaelt seine Identitaet (nur x86: dort kopiert es).
cat > "$TMP/a.lyx" <<'LYX'
type P = struct { x: int64; y: int64; };
fn mk(): P { var p: P; p.y := 42; return p; }
fn f(): (P, f64) { return (mk(), 2.5); }
fn g(p: ^P): (^P, int64) { return (p, 1); }
fn main(): int64 {
  var t, u := f(); var w: f64 := 1.5; PrintLn(w); var r: int64 := t.y; PrintLn(r);
  var o: P; o.y := 1; var q, n := g(@o); var z: ^P := q as ^P; z^.y := 9; var s: int64 := o.y; PrintLn(s); return 0;
}
LYX
"$LYXC" "$TMP/a.lyx" -o "$TMP/a.x" --std-path="$ROOT" > "$TMP/l" 2>&1; o="$("$TMP/a.x" 2>&1)"
[ "$o" = $'1.500000\n42\n9' ] && pass "x86: Aufruf im Tupel ueberlebt, ^P bleibt Zeiger (#3894)" || fail "x86 Aufruf/^P im Tupel: war [$(echo $o)]"
[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
