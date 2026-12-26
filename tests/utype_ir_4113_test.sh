#!/usr/bin/env bash
# tests/utype_ir_4113_test.sh -- #4113 (Teil): `match`-Wert und importierte `pub var`/`con` mit
# Einheit auf arm64/riscv64, fn-Typ mit Einheit (auch x86: Closure/`new`); `match` mit f64-Faellen ist f64 (auch x86).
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
mkdir -p "$TMP/u"; cd "$TMP" || exit 1
printf '%s\n' 'unit u.v;' 'pub dim L;' 'pub utype M: L = 1;' 'pub utype Km: L = 1000;' 'pub var gv: Km := 2;' 'pub con gc: Km := 3;' > u/v.lyx
printf '%s\n' 'import u.v;' 'fn main(): int64 { var a: M := gv; var b: M := gc; gv := a + b; PrintLn(a); PrintLn(b); PrintLn(gv); return 0; }' > iv.lyx
printf '%s\n' 'dim L;' 'utype M: L = 1;' 'fn main(): int64 { var k: M := 2; var n: int64 := 1; var r: M := match n { case 1 => k; case _ => 3 as M; }; PrintLn(r);' \
  ' var x: f64 := 1.5; var q := match n { case 1 => x; case _ => 2.5; }; PrintLn((q * 2.0) as int64); PrintLn(((match n { case 1 => x; case _ => 2.5; }) * 2.0) as int64); return 0; }' > ma.lyx
lauf() {
  local a q o
  for a in x86 arm64 riscv64; do
    rm -f p
    if [ $a = x86 ]; then "$LYXC" "$2" --std-path="$ROOT" -o p > log 2>&1; q=""
    else "$LYXC" "$2" --std-path="$ROOT" --target=$a -o p > log 2>&1; [ $a = arm64 ] && q="$QEMU_ARM64" || q="$QEMU_RISCV64"; fi
    o="$([ -x p ] && $q ./p 2>&1 | tr '\n' ' ')"
    [ "$o" = "$3 " ] && pass "$a: $1" || fail "$a: $1 -- [$o] statt [$3] $(grep -m1 error log)"
  done
}
lauf "importierte pub var/con mit Einheit" iv.lyx "2000.000000 3000.000000 5.000000"
lauf "match-Wert mit Einheit und f64" ma.lyx "2.000000 3 3"
# fn-Typ mit Einheit: Km als Argument, M als Ergebnis -- beide Wandlungen sichtbar
# (2.0 Km -> 2000.0 M). Jede Zeile war vor dem Fix auf arm64/riscv64 abgewiesen.
H='dim L; utype M: L = 1; utype Km: L = 1000;
type F = fn(Km): M;
fn zur(x: Km): M { PrintLn(x); return x; }
fn falsch(x: M): M { return x; }'
m='fn main(): int64 { var k: Km := 2; '
p() { printf '%s\n' "$H" "$2" > f.lyx; lauf "$1" f.lyx "$3"; }
W="2.000000 2000.000000"
p "Alias" "$m var f: F := zur; var r: M := f(k); PrintLn(r); return 0; }" "$W"
p "Feld (Struct)" "type S = struct { f: F; }; $m var s: S; s.f := zur; var r: M := s.f(k); PrintLn(r); return 0; }" "$W"
p "Feld (Klasse, Konstruktor, self)" "type C = class { f: F; fn Create(f: F) { self.f := f; } fn go(): M { var k: Km := 2; return self.f(k); } }; $m var c: C := new C(zur); PrintLn(c.go()); return 0; }" "$W"
p "Modulvariable" "var g: fn(Km): M := zur; var h: F; $m h := g; var r: M := h(k); PrintLn(r); return 0; }" "$W"
p "Rueckgabe, mk()(k), ohne Typangabe" "fn mk(): F { return zur; } $m var f := mk(); var r: M := f(k); r := mk()(k); PrintLn(r); return 0; }" "2.000000 2.000000 2000.000000"
p "Array" "$m var a: [2]F; a[1] := zur; var r: M := a[1](k); PrintLn(r); return 0; }" "$W"
p "Methodenparameter" "type C = class { fn ap(f: F, k: Km): M { return f(k); } }; $m var c: C := new C(); var r: M := c.ap(zur, k); PrintLn(r); return 0; }" "$W"
p "Closure-Parameter" "$m var f := fn(x: Km): M { PrintLn(x); return x; }; var r: M := f(k); PrintLn(r); return 0; }" "$W"
p "Closure faengt und liefert Km als M" "$m var q: Km := 2; var f := fn(): M { return q; }; PrintLn(f()); return 0; }" "2000.000000"
p "Kopie, Ergebnis im Ausdruck" "$m var f: F := zur; var g := f; PrintLn(g(k) + 1 as M); return 0; }" "2.000000 2001.000000"
p "Feld und Funktion gleichen Namens" "type S = struct { zur: fn(M): M; }; $m var s: S; s.zur := falsch; var r: M := s.zur(k); PrintLn(r); r := zur(k); PrintLn(r); return 0; }" "2000.000000 $W"
printf '%s\n' 'unit u.a;' 'pub dim L;' 'pub utype M: L = 1;' 'pub utype Km: L = 1000;' 'pub type F = fn(Km): M;' > u/a.lyx
printf '%s\n' 'import u.a;' 'fn zur(x: Km): M { PrintLn(x); return x; }' 'var g: F := zur;' 'fn main(): int64 { var k: Km := 2; var f: F := zur; var r: M := f(k); PrintLn(r); r := g(k); PrintLn(r); return 0; }' > imp.lyx
lauf "importierter Alias" imp.lyx "$W $W"

# Gegenprobe: falsche Einheit fliesst in ein fn-Ziel -- laut, kein Erzeugnis.
laut() { # name, rumpf
  printf '%s\n' "$H" "$2" > n.lyx; local a t
  for a in x86 arm64 riscv64; do
    rm -f p; t=""; [ $a != x86 ] && t=--target=$a
    "$LYXC" n.lyx --std-path="$ROOT" $t -o p > log 2>&1
    [ ! -e p ] && grep -q "Einheit" log && pass "$a weist ab: $1" || fail "$a: $1 $(grep -m1 error log)"
  done
}
laut "Feld" "type S = struct { f: F; }; $m var s: S; s.f := falsch; return 0; }"
laut "Array-Literal" "$m var a: [2]F := [zur, falsch]; return 0; }"
laut "Modulvariable" "var g: F := falsch; $m return 0; }"
laut "Rueckgabe" "fn mk(): F { return falsch; } $m return 0; }"
laut "Methodenparameter" "type C = class { fn ap(f: F): int64 { return 0; } }; $m var c: C := new C(); c.ap(falsch); return 0; }"
laut "Konstruktor" "type C = class { fn Create(f: F) { } }; $m var c: C := new C(falsch); return 0; }"
laut "Closure an Ziel" "$m var f: F := fn(x: M): M { return x; }; return 0; }"
laut "Zuweisung an abgeleitete Variable" "$m var f := fn(x: Km): M { return x; }; f := falsch; return 0; }"
laut "dynamisches Array" "$m var a: array<F>; a.push(falsch); return 0; }"
laut "fn-Wert als Zahl" "$m var p: int64 := 0; var f: F := zur; p := f as int64; return 0; }"
# Werte ohne Einheit an Ziele mit Einheit: nur die Flusspruefung faengt sie.
P='fn plain(x: f64): f64 { return x; }'
laut "plain an Feld" "$P type S = struct { f: F; }; $m var s: S; s.f := plain; return 0; }"
laut "plain an Array" "$P $m var a: [2]F := [zur, plain]; return 0; }"
C='type C = class { fn Create(f: F) { var k: Km := 2; var r: M := f(k); PrintLn(r); } }; type D = class extends C {};'
laut "plain an geerbten Konstruktor" "$P $C $m var p: fn(f64): f64 := plain; var d: D := new D(p); return 0; }"
laut "plain an super.Create" "$P $C type E = class extends C { fn Create() { super.Create(plain); } }; $m var d: E := new E(); return 0; }"
laut "method-Alias mit falscher Funktion" "$P type TM = method(Km): M; $m var f: TM := plain; return 0; }"
p "geerbter Konstruktor und super.Create" "$C type E = class extends C { fn Create() { super.Create(zur); } }; $m var d: D := new D(zur); var e: E := new E(); return 0; }" "$W $W"
p "method-Alias mit blanker Funktion" "type TM = method(Km): M; $m var f: TM := zur; var r: M := f(k); PrintLn(r); return 0; }" "$W"
echo "Summary: $FAIL FAIL"; [ $FAIL = 0 ]
