#!/usr/bin/env bash
# tests/importmethode_args_4018_test.sh -- #4018: Methoden IMPORTIERTER Klassen.
# Argumenttypen wurden nicht geprueft (pchar an f64 ergab still 0), und
# `m(b: 2, a: 1)` galt still als positionell (Ausgabe 21 statt Fehler).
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
cat > "$TMP/u/k.lyx" <<'EOF2'
unit u.k;
pub type K = class {
  fn Create(a: int64, b: int64) { PrintLn(a * 10 + b); }
  fn m(a: int64, b: int64) { PrintLn(a * 10 + b); }
  virtual fn v(x: f64) { PrintLn(x); }
  static fn st(x: f64) { PrintLn(x); }
  fn f(x: f64) { PrintLn(x); }
  fn s(x: pchar) { PrintLn(x); }
  fn g(p: int64) { PrintLn(StrLen(p as pchar)); }
};
EOF2
cat > "$TMP/g.lyx" <<'EOF'
import u.k;
con N: int64 := 4;
type H = struct { k: K; };
type E = class extends K { fn Create() { super.Create(1, 2); } };
type E2 = class extends K { fn Create() { super.Create(b: 4, a: 3); } };
fn main(): int64 {
  var k: K := new K(1, 2);
  var e: E := new E();
  var h: H; h.k := k;
  k.f(3); k.f(-3); k.f(N); k.f(-N); k.f(2.5); k.v(5); K.st(6); h.k.f(7); e.f(8); k.s("ok"c); k.g("abc"c as int64);
  k.m(b: 2, a: 1); k.v(x: 9); K.st(x: 9); e.m(b: 4, a: 3); h.k.m(5, b: 6);
  var n: K := new K(b: 2, a: 1); var j: E2 := new E2();
  return 0;
}
EOF
ziele_lauf "$TMP/g.lyx" --std-path="$ROOT" -I "$TMP"
W="12 12 3.000000 -3.000000 4.000000 -4.000000 2.500000 5.000000 6.000000 7.000000 8.000000 ok 3 12 9.000000 9.000000 34 56 12 34"
for z in x86 arm64 riscv64; do
  eval "o=\$OUT_$z"; o="$(echo $o)"
  [ "$o" = "$W" ] && pass "$z: Ganzzahlkonstante an f64, Adresse an int64" || fail "$z: [$o] $(eval "cat $TMP/log_$z" | grep -i error | head -2)"
done
laut() { # name, rumpf, meldung
  printf 'import u.k;\ntype H = struct { k: K; };\nfn main(): int64 { var k: K := new K(1, 2); var i: int64 := 2; %s return 0; }\n' "$2" > "$TMP/n.lyx"
  local t
  for t in x86_64 arm64; do
    rm -f "$TMP/n"; "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -I "$TMP" --target=$t -o "$TMP/n" > "$TMP/l" 2>&1; rc=$?
    [ $rc != 0 ] && grep -q "$3" "$TMP/l" && [ ! -e "$TMP/n" ] && pass "$t weist ab: $1" || fail "$t: $1 rc $rc $(grep -i error "$TMP/l" | head -2)"
  done
}
laut "int-Variable an f64" 'k.f(i);' "falschem Typ"
laut "pchar an f64" 'k.f("x"c);' "falschem Typ"
laut "int an pchar" 'k.s(5);' "falschem Typ"
laut "f64 an int64" 'k.m(1.5, 2);' "falschem Typ"
laut "Konstruktor, falscher Typ" 'var q: K := new K(1.5, 2);' "falschem Typ"
laut "Feld-Empfaenger" 'var h: H; h.k := k; h.k.f("x"c);' "falschem Typ"
laut "unbekannter Name" 'k.m(c: 2, a: 1);' "unbekannter Parametername"
laut "doppelt belegt" 'k.m(1, a: 2);' "doppelt belegt"
laut "positionell nach benannt" 'k.m(a: 1, 2);' "positionelles Argument nach"
laut "Luecke" 'k.m(b: 1);' "ohne Argument"
laut "benannt, Konstruktor, falscher Name" 'var q: K := new K(c: 2, a: 1);' "unbekannter Parametername"

# Methoden DIESER Datei (Klasse, Interface, Konstruktor, super, statisch, geerbt)
cat > "$TMP/g.lyx" <<'EOF'
type I = interface { fn m(a: int64, b: int64); };
type C = class implements I {
  fn Create(a: int64, b: int64) { PrintLn(a * 10 + b); }
  fn m(a: int64, b: int64) { PrintLn(a * 10 + b); }
  static fn st(a: int64, b: int64) { PrintLn(a * 10 + b); }
  fn d(a: int64, b: int64 = 7) { PrintLn(a * 10 + b); }
  fn s() { self.m(b: 2, a: 1); }
};
type D = class extends C { fn Create() { super.Create(b: 2, a: 1); } fn m(a: int64, b: int64) { super.m(b: 2, a: 1); } };
fn main(): int64 {
  var c: C := new C(b: 2, a: 1); c.m(b: 2, a: 1); C.st(b: 2, a: 1); c.d(b: 7, a: 1); c.s();
  var i: I := c; i.m(b: 2, a: 1);
  var e: D := new D(); e.m(5, 5); e.d(b: 2, a: 1);
  return 0;
}
EOF
ziele_lauf "$TMP/g.lyx" --std-path="$ROOT"
W="12 12 12 17 12 12 12 12 12"
for z in x86 arm64 riscv64; do
  eval "o=\$OUT_$z"; o="$(echo $o)"
  [ "$o" = "$W" ] && pass "$z: benannte Argumente, Methoden dieser Datei" || fail "$z lokal: [$o] $(eval "cat $TMP/log_$z" | grep -i error | head -2)"
done
# #4039: eine Luecke vor einem belegten Parameter gilt an Methoden wie an freien Funktionen.
printf 'type C = class { fn d(a: int64 = 1, b: int64 = 2) { PrintLn(a * 10 + b); } };\nfn main(): int64 { var c: C := new C(); c.d(b: 3); return 0; }\n' > "$TMP/n.lyx"
ziele_lauf "$TMP/n.lyx" --std-path="$ROOT"
[ "$OUT_x86 $OUT_arm64 $OUT_riscv64" = "13 13 13" ] && pass "Luecke, lokale Methode: 13 auf allen Zielen" || fail "Luecke lokal: [$OUT_x86|$OUT_arm64|$OUT_riscv64]"
printf 'unit u.i;\npub type I = interface { fn m(a: int64, b: int64); };\npub type C = class implements I { fn m(a: int64, b: int64) { PrintLn(a * 10 + b); } };\npub fn mk(): I { return new C(); }\npub fn inner() { var c: C := new C(); c.m(b: 2, a: 1); }\n' > "$TMP/u/i.lyx"
printf 'import u.i;\nfn main(): int64 { var i: I := mk(); i.m(b: 2, a: 1); return 0; }\n' > "$TMP/n.lyx"
"$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/n2" > "$TMP/l" 2>&1; rc=$?
[ $rc != 0 ] && grep -q "benannte Argumente" "$TMP/l" && pass "weist ab: benannt, importiertes Interface" || fail "Interface importiert rc $rc"
# Aufruf IM Unit-Rumpf (#4039: auch auf dem IR-Weg nach Namen).
printf 'import u.i;\ncon A: int64 := 1;\ncon B: int64 := 2;\nfn h(): int64 { return A + B; }\nfn main(): int64 { inner(); return 0; }\n' > "$TMP/g.lyx"
ziele_lauf "$TMP/g.lyx" --std-path="$ROOT" -I "$TMP"
[ "$OUT_x86 $OUT_arm64 $OUT_riscv64" = "12 12 12" ] && pass "benannt im Unit-Rumpf, alle Ziele" || fail "Unit-Rumpf: [$OUT_x86|$OUT_arm64|$OUT_riscv64]"

[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
