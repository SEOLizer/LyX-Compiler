#!/usr/bin/env bash
# tests/utype_x86_4011_test.sh -- #4011: x86-64 rechnete `utype` auf mehreren
# Wegen still nicht um (Parameter, Rueckgabe, Tupel, unaeres Minus, Zuweisung an
# Modulvariable, `con`, `match`) -- `Km` nach `M` ergab 2 statt 2000. Gemessen
# werden WERTE; was x86-64 nicht umsetzt, muss laut abweisen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
H='dim L;
utype M: L = 1;
utype Km: L = 1000;
utype W: L = 1 wraps 0..99;'
lauf() { # -> Ausgabe von $TMP/g.lyx in $O
  rm -f "$TMP/g"; "$LYXC" "$TMP/g.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/g" > "$TMP/l" 2>&1
  [ -x "$TMP/g" ] && O="$(echo $( (ulimit -v 3000000; "$TMP/g") 2>&1))" || O="$(grep -i error "$TMP/l" | head -2)"
}
gleich() { # name, quelle, erwartet
  printf '%s\n' "$H" "$2" > "$TMP/g.lyx"; lauf
  [ "$O" = "$3" ] && pass "$1" || fail "$1 -- [$O] statt [$3]"
}

gleich "Parameter, Rueckgabe, >6 Argumente, Literal bleibt" 'fn f(x: M): int64 { return x as int64; }
fn r(): M { var a: Km := 2; return a; }
fn same(x: Km): int64 { return x as int64; }
fn viele(p: int64, q: int64, s: int64, t: int64, u: int64, v: int64, x: M): int64 { return x as int64; }
fn main(): int64 { var a: Km := 2; PrintLn(f(a)); PrintLn(r() as int64); PrintLn(same(a)); PrintLn(f(5)); PrintLn(viele(1,2,3,4,5,6,a)); return 0; }' \
  "2000 2000 2 5 2000"
gleich "Methode, virtuell, Konstruktor, Methodenergebnis" 'type K = class { v: M; fn Create(x: M) { self.v := x; } fn mm(x: M): int64 { return x as int64; } virtual fn vm(x: M): int64 { return x as int64; } fn hol(): Km { return 3 as Km; } };
fn main(): int64 { var a: Km := 2; var k: K := new K(a); PrintLn(k.v as int64); PrintLn(k.mm(a)); PrintLn(k.vm(a)); var m: M := k.hol(); PrintLn(m as int64); return 0; }' \
  "2000 2000 2000 3000"
gleich "Ganzzahlausdruck und wraps an Parameter und Rueckgabe" 'fn calc(): int64 { return 7; }
fn f(x: M): int64 { return x as int64; } fn ri(): M { return calc(); }
fn rw(x: W): int64 { return x as int64; }
fn main(): int64 { var i: int64 := 362; PrintLn(f(calc())); PrintLn(ri() as int64); PrintLn(rw(i as W)); PrintLn(rw(i)); return 0; }' \
  "7 7 62 62"
gleich "Tupel" 'fn t(): (M, W) { var a: Km := 2; return (a, 362 as W); }
fn main(): int64 { var p, r := t(); PrintLn(p as int64); PrintLn(r as int64); return 0; }' "2000 62"
gleich "unaeres Minus" 'fn main(): int64 { var a: Km := 2; var b: M := -a; PrintLn(b as int64); b := -a + 5 as M; PrintLn(b as int64); return 0; }' \
  "-2000 -1995"
gleich "Modulvariable und con" 'var k: Km := 2; var n: M := 0; con C: Km := 2.5; var g: M := 3; var h: M := C;
fn main(): int64 { n := k; PrintLn(n as int64); var m: M := C; PrintLn(m as int64); PrintLn(g as int64); PrintLn(h as int64); n := C; PrintLn(n as int64); return 0; }' \
  "2000 2500 3 2500 2500"
gleich "Local ohne Einheit verdeckt die Modulvariable" 'var k: Km := 2;
fn main(): int64 { var k: int64 := 4; var m: M := k; PrintLn(m as int64); return 0; }' "4"
gleich "match" 'fn main(): int64 { var i: int64 := 1; var m: M := match i { case 1 => 2.5 case _ => 1.5 }; PrintLn((m * 2) as int64); var a: Km := 2; var n: M := match i { case 1 => a case _ => a }; PrintLn(n as int64); return 0; }' \
  "5 2000"
printf '%s\n' 'dim L; utype M: L = 1; fn calc(): int64 { return 7; }
type S = struct { a: [2]M; }; var g: [2]M;
fn main(): int64 { var i: int64 := 5; var xs: [2]M; xs[0] := calc(); PrintLn(xs[0] as int64); var s: S; s.a[0] := calc(); PrintLn(s.a[0] as int64); g[0] := i; PrintLn(g[0] as int64); var ys: [2]M := [calc(), i]; PrintLn(ys[1] as int64); return 0; }' > "$TMP/g.lyx"; lauf
[ "$O" = "7 7 5 5" ] && pass "Faktor 1: Array-Element aus Ganzzahlausdruck" || fail "Element [$O]"

mkdir -p "$TMP/u"
printf 'unit u.e4;\npub dim L;\npub utype M: L = 1;\npub utype Km: L = 1000;\n' > "$TMP/u/e4.lyx"
printf 'unit u.g4;\nimport u.e4;\npub var gm: Km := 2;\npub con CK: Km := 3;\npub fn ff(x: M): int64 { return x as int64; }\npub type K = class { fn st(x: M): int64 { return x as int64; } };\n' > "$TMP/u/g4.lyx"
printf 'import u.e4;\nimport u.g4;\nfn main(): int64 { var m: M := gm; PrintLn(m as int64); m := CK; PrintLn(m as int64); var a: Km := 4; PrintLn(ff(a)); var k: K := new K(); PrintLn(k.st(a)); return 0; }\n' > "$TMP/g.lyx"; lauf
[ "$O" = "2000 3000 4000 4000" ] && pass "importiert: Variable, con, Funktion, Methode" || fail "importiert [$O]"

printf 'import u.e4;\nimport u.g4;\nfn main(): int64 { var a: Km := 4; var k: K := new K(); PrintLn(k.st(x: a)); return 0; }\n' > "$TMP/g.lyx"; lauf
[ "$O" = 4000 ] && pass "benanntes Argument an importierte Methode" || fail "benanntes Argument [$O]"

printf 'unit u.q4;\nimport u.e4;\npub fn t1(): int64 { var a: Km := 2; var xs: [2]M; xs[0] := a; return xs[0] as int64; }\npub fn fd(x: M, y: int64 = 1): int64 { return x as int64; }\n' > "$TMP/u/q4.lyx"
printf 'import u.e4;\nimport u.q4;\nfn main(): int64 { var a: Km := 2; PrintLn(t1()); PrintLn(fd(a)); return 0; }\n' > "$TMP/g.lyx"; lauf
[ "$O" = "2000 2000" ] && pass "in der importierten Unit: Element; Vorgabewert" || fail "Unit [$O]"

gleich "Array-Element: lesen, schreiben, push, for-in, Literale, global" 'con CK: Km := 3; var k: Km := 4; var g: [2]M; var gc: [2]M := [CK, 1]; var gd: [2]M := [k, 1];
fn main(): int64 { var a: Km := 2; var xs: [2]M; xs[0] := a; PrintLn(xs[0] as int64); var ys: [2]M := [a, 7]; PrintLn(ys[0] as int64); PrintLn(ys[1] as int64); g[0] := a; PrintLn(g[0] as int64); PrintLn(gc[0] as int64); PrintLn(gd[0] as int64); var q: Km := xs[0]; PrintLn(q as int64); var d: array<M>; d.push(a); PrintLn(d[0] as int64); var s: int64 := 0; for x in xs { var z: M := x; s := s + z as int64; } PrintLn(s); return 0; }' \
  "2000 2000 7 2000 3000 4000 2 2000 2000"
gleich "Erfassung, Felder ueber andere Basen, Struct-Literal, Interface" 'var z: M := 5;
type S = struct { k: Km; d: M; };
type O = struct { s: S; };
type C = class { k: Km; fn g(): int64 { var m: M := self.k; return m as int64; } };
type I = interface { fn q(x: M): int64; };
type Q = class implements I { fn q(x: M): int64 { return x as int64; } };
fn hol(): S { var s: S; s.k := 2; return s; }
fn main(): int64 { var z: Km := 2; var f := fn(): int64 { var m: M := z; return m as int64; }; PrintLn(f()); var xs: [2]S; xs[0].k := 2; var m: M := xs[0].k; PrintLn(m as int64); m := hol().k; PrintLn(m as int64); var c: C := new C(); c.k := 2; PrintLn(c.g()); var o: O; o.s.k := 2; m := o.s.k; PrintLn(m as int64); var t: S := S { d: z }; PrintLn(t.d as int64); var q: Q := new Q(); var i: I := q; PrintLn(i.q(z)); return 0; }' \
  "2000 2000 2000 2000 2000 2000 2000"
gleich "kein falscher Alarm: int-Ergebnis und gleichnamiges Local" 'fn n(x: Km): int64 { return x as int64; } fn d(x: M): int64 { return 1; }
fn main(): int64 { var a: Km := 2; var m: M := n(a); PrintLn(m as int64); var d: int64 := 3; PrintLn(d); return 0; }' "2 3"

gleich "Array im Feld, als Parameter, zweidimensional" 'type S = struct { a: [2]M; };
fn f(a: [2]M): int64 { return a[1] as int64; }
fn main(): int64 { var a: Km := 2; var s: S; s.a[0] := a; PrintLn(s.a[0] as int64); var xs: [2]M; xs[1] := a; PrintLn(f(xs)); var g: [2][2]M; g[1][1] := a; PrintLn(g[1][1] as int64); return 0; }' \
  "2000 2000 2000"
gleich "nicht erkannter f64-Wert bleibt unangetastet" 'type K = class { fn v(): f64 { return 2.5; } };
fn r(): f64 { return 2.5; }
fn p(x: M) { PrintLn((x * 2) as int64); }
fn main(): int64 { var k: K := new K(); var f := r; p(k.v()); p(f()); var ys: [2]M; ys[1] := f(); PrintLn((ys[1] * 2) as int64); return 0; }' \
  "5 5 5"

# Units, die die utypes nur importieren, werden geprueft.
printf 'unit u.w4;\nimport u.e4;\nfn d(x: M): int64 { return x as int64; }\npub fn w(): int64 { var a: Km := 2; var f := d; return f(a); }\n' > "$TMP/u/w4.lyx"
printf 'import u.w4;\nfn main(): int64 { PrintLn(w()); return 0; }\n' > "$TMP/g.lyx"; rm -f "$TMP/g"
"$LYXC" "$TMP/g.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/g" > "$TMP/l" 2>&1; rc=$?
[ $rc != 0 ] && grep -q "#4011" "$TMP/l" && pass "weist ab: Funktionswert in importierter Unit" || fail "importierte Unit rc $rc"

# std.units neben eigenem Typ `V` und einem `<K>`: der Verbund geht vor.
printf 'import std.units;\ntype V = struct { x: int64; };\nfn f(p: V): int64 { return p.x; }\nfn g2(p: V): V { return p; }\nfn main(): int64 { var k: V; k.x := 3; var r: V := g2(k); PrintLn(f(r)); return 0; }\n' > "$TMP/g.lyx"; lauf
[ "$O" = 3 ] && pass "eigener Typ verdeckt den utype-Namen" || fail "Namenskollision [$O]"

laut() { # name, quelle
  printf '%s\n' "$H" "$2" > "$TMP/g.lyx"; rm -f "$TMP/g"
  "$LYXC" "$TMP/g.lyx" -o "$TMP/g" > "$TMP/l" 2>&1; local rc=$?
  [ $rc != 0 ] && grep -q "#4011" "$TMP/l" && [ ! -e "$TMP/g" ] && pass "weist ab: $1" || fail "$1 rc $rc"
}
laut "zwei Einheiten als Array-Element" 'fn main(): int64 { var xs: [2]M; var ys: [2]Km; return 0; }'
laut "Alias auf utype" 'type K2 = Km; fn main(): int64 { var a: K2 := 2; return 0; }'
laut "fn-Typ" 'fn d(x: M): M { return x; } fn main(): int64 { var f: fn(Km): M := d; return 0; }'
laut "match mit int- und f64-Zweig" 'fn main(): int64 { var i: int64 := 2; var m: M := match i { case 1 => 2.5 case _ => 1 }; return 0; }'
laut "Funktion als Wert" 'fn d(x: M): M { return x; } fn main(): int64 { var f := d; return 0; }'
laut "Typargument" 'fn id<T>(x: T): T { return x; } fn main(): int64 { var a: Km := 2; var m: M := id<Km>(a); return 0; }'
laut "Closure-Parameter" 'fn main(): int64 { var f := fn(x: M): int64 { return 1; }; return 0; }'
laut "Einheit durch Builtin verloren" 'fn main(): int64 { var a: Km := 2; var m: M := fAbs(a); return 0; }'

[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
