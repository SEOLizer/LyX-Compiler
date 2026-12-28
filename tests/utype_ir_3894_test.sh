#!/usr/bin/env bash
# tests/utype_ir_3894_test.sh -- #3894: Einheitentypen auf arm64/riscv64. Bis
# dahin lagen sie als Ganzzahl ohne Umrechnung (`Km` nach `M`: 2 statt 2000).
# Gemessen werden WERTE, x86-64 gegen beide IR-Ziele (x86 selbst: #4011,
# tests/utype_x86_4011_test.sh). Nicht umgesetzte Wege muessen laut abweisen.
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
H='dim L;
utype M: L = 1;
utype Km: L = 1000;'
gleich() { # name, quelle, erwartet, ziele
  printf '%s\n' "$H" "$2" > "$TMP/g.lyx"; ziele_lauf "$TMP/g.lyx"
  local z o
  for z in $4; do eval "o=\$OUT_$z"; o="$(echo $o)"
    [ "$o" = "$3" ] && pass "$z: $1" || fail "$z: $1 -- [$o] statt [$3]"; done
}
ALLE="x86 arm64 riscv64"; IR="arm64 riscv64"

gleich "Init, Zuweisung, as" 'fn main(): int64 { var a: Km := 2; var b: M := a; PrintLn(b as int64); b := a; PrintLn(b); var k: Km := 2500 as M; PrintLn(k); return 0; }' \
  "2000 2000.000000 2.500000" "$ALLE"
gleich "Binop und Vergleich" 'fn main(): int64 { var a: Km := 1; var b: M := 500; var c: M := b + a; PrintLn(c); var d: Km := a - b; PrintLn(d); if (b > a) { PrintLn("bad"); } else { PrintLn("ok"); } if (a == 1000 as M) { PrintLn("eq"); } return 0; }' \
  "1500.000000 0.500000 ok eq" "$ALLE"
gleich "Skalierung und +=" 'fn main(): int64 { var a: Km := 2; var b: M := 5; b += a; PrintLn(b); var c: M := a * 3; PrintLn(c); var h: M := a / 2; PrintLn(h); return 0; }' \
  "2005.000000 6000.000000 1000.000000" "$ALLE"
gleich "Feld, ^S, Array von Structs" 'type S = struct { d: M; e: Km; };
fn main(): int64 { var s: S; var a: Km := 2; s.d := a; PrintLn(s.d); s.e := s.d; PrintLn(s.e); var p: ^S := @s; p^.d := a; PrintLn(s.d); var v: [2]S; v[1].d := a; PrintLn(v[1].d); return 0; }' \
  "2000.000000 2.000000 2000.000000 2000.000000" "$ALLE"
gleich "abgeleitete Groesse" 'dim T; utype H: T = 3600; dim V = L / T; utype Mps: V = 1;
fn main(): int64 { var s: Km := 36; var t: H := 1; var v: Mps := s / t; PrintLn(v); return 0; }' "10.000000" "$ALLE"
gleich "unaeres Minus" 'fn main(): int64 { var a: Km := 2; var n: M := -a; PrintLn(n); return 0; }' "-2000.000000" "$ALLE"
gleich "Modulvariable und con" 'var g: M := 3; var k: Km := 2; var h: M := k; con C: Km := 2; var hc: M := C;
fn main(): int64 { PrintLn(g); PrintLn(h); g := k; PrintLn(g); g += k; PrintLn(g); PrintLn(hc); var m: M := C; PrintLn(m); return 0; }' \
  "3.000000 2000.000000 2000.000000 4000.000000 2000.000000 2000.000000" "$ALLE"

gleich "@redundant und verschachteltes Feld" 'type S = struct { d: M; }; type T = struct { s: S; };
fn main(): int64 { var t: T; var a: Km := 2; t.s.d := a; PrintLn(t.s.d); @redundant var m: M := a; PrintLn(m); return 0; }' "2000.000000 2000.000000" "$ALLE"

# Faktor 1: ein utype nimmt Ganzzahlausdruecke an und liegt als f64 -- an JEDER
# Stelle muss gewandelt werden (x86 laesst sie dort als Bitmuster, liest 0).
printf '%s\n' 'dim L; utype M: L = 1; fn calc(): int64 { return 7; }
type C = class { v: M; fn Create(x: M) { self.v := x; } virtual fn f(x: M) { PrintLn(x); } };
type D = class extends C { override fn f(x: M) { super.f(calc()); } };
fn g(x: M) { PrintLn(x); }
fn r(): M { return calc(); }
fn t(): (M, int64) { return (calc(), 1); }
fn main(): int64 { g(calc()); PrintLn(r()); var xs: [2]M; xs[0] := calc(); PrintLn(xs[0]); var a, b := t(); PrintLn(a);
  var c: C := new C(calc()); PrintLn(c.v); c.f(calc()); var d: C := new D(3); d.f(1); return 0; }' > "$TMP/f1.lyx"
ziele_lauf "$TMP/f1.lyx"
for z in $ALLE; do eval "o=\$OUT_$z"; w="7.000000 7.000000 7.000000 7.000000 7.000000 7.000000 7.000000"; [ "$(echo $o)" = "$w" ] && pass "$z: Faktor 1 mit Ganzzahlausdruck" || fail "$z: Faktor 1 [$(echo $o)]"; done

# Importierte utype, Struct und Klasse; std.units neben eigenem `V` und `<K>`.
mkdir -p "$TMP/u"
printf 'unit u.e5;\npub dim L;\npub utype M: L = 1;\npub utype Km: L = 1000;\n' > "$TMP/u/e5.lyx"
printf 'unit u.s5;\nimport u.e5;\npub type S = struct { d: M; };\npub type C = class { k: Km; };\n' > "$TMP/u/s5.lyx"
printf 'import u.e5;\nimport u.s5;\nfn main(): int64 { var a: Km := 2; var s: S; s.d := a; PrintLn(s.d); var c: C := new C(); c.k := s.d; PrintLn(c.k); var m: M := c.k; PrintLn(m); return 0; }\n' > "$TMP/i.lyx"
ziele_lauf "$TMP/i.lyx" --std-path="$ROOT" -I "$TMP"
for z in $ALLE; do eval "o=\$OUT_$z"; [ "$(echo $o)" = "2000.000000 2.000000 2000.000000" ] && pass "$z: importierte Einheiten am Feld" || fail "$z: importiert [$(echo $o)]"; done
printf 'import std.units;\ntype V = struct { x: int64; };\nfn id<K>(v: K): K { return v; }\nfn f(p: V): int64 { return p.x; }\nfn main(): int64 { var k: V; k.x := id<int64>(3); PrintLn(f(k)); return 0; }\n' > "$TMP/c.lyx"
ziele_lauf "$TMP/c.lyx" --std-path="$ROOT"
for z in $ALLE; do eval "o=\$OUT_$z"; [ "$(echo $o)" = 3 ] && pass "$z: eigener Typ verdeckt den utype-Namen" || fail "$z: Namenskollision [$(echo $o)]"; done

# Faktor 1 und ohne Einheiten: Parameter und Rueckgabe bleiben erlaubt.
printf '%s\n' 'dim L; utype M: L = 1; fn f(x: M): M { return x; } fn main(): int64 { var a: M := 2; PrintLn(f(a)); PrintLn(f(3)); return 0; }' > "$TMP/e.lyx"
ziele_lauf "$TMP/e.lyx"
for z in $ALLE; do eval "o=\$OUT_$z"; [ "$(echo $o)" = "2.000000 3.000000" ] && pass "$z: Faktor 1 ueber Parameter" || fail "$z: Faktor 1 [$(echo $o)]"; done

# range/wraps: Wert im Bereich, ausserhalb (Abbruch) und Umlauf.
W='dim G; utype P: G = 1 range 0..100; utype W: G = 1 wraps 0..99; fn z(v: int64): int64 { return v; }'
printf '%s\n' "$W" 'fn main(): int64 { var i: int64 := z(362); var w: W := i as W; PrintLn(w); w := z(0 - 1) as W; PrintLn(w); var q: W := 98; w := w + q; PrintLn(w); var a: int64 := z(100); var p: P := a as P; PrintLn(p); return 0; }' > "$TMP/w.lyx"
ziele_lauf "$TMP/w.lyx"
for z in $ALLE; do eval "o=\$OUT_$z"; [ "$(echo $o)" = "62.000000 99.000000 97.000000 100.000000" ] && pass "$z: wraps und Grenzwert" || fail "$z: wraps [$(echo $o)]"; done
printf '%s\n' "$W" 'type S = struct { p: P; };' 'fn main(): int64 { var s: S; var a: int64 := z(101); s.p := a as P; PrintLn("weiter"); return 0; }' > "$TMP/r.lyx"
for t in arm64 riscv64; do
  q="$QEMU_ARM64"; [ $t = riscv64 ] && q="$QEMU_RISCV64"
  "$LYXC" "$TMP/r.lyx" --target=$t -o "$TMP/r.$t" > "$TMP/l" 2>&1; o="$("$q" "$TMP/r.$t" 2>&1)"; rc=$?
  [ $rc != 0 ] && echo "$o" | grep >/dev/null -c "unit value out of range" && ! echo "$o" | grep >/dev/null -c weiter && pass "$t: range bricht ab" || fail "$t: range rc $rc [$o]"
done

# Nicht umgesetzt: laut, kein Erzeugnis.
laut() { # name, quelle
  printf '%s\n' "$H" "$2" > "$TMP/n.lyx"; local t
  for t in $IR; do
    rm -f "$TMP/n.$t"; "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -I "$TMP" --target=$t -o "$TMP/n.$t" > "$TMP/l" 2>&1; rc=$?
    [ $rc != 0 ] && grep -q "#3894" "$TMP/l" && [ ! -e "$TMP/n.$t" ] && pass "$t weist ab: $1" || fail "$t: $1 rc $rc"
  done
}
# #4042: Methoden/Konstruktor, Elemente, Tupel, Typargument, fn-Typ -- WERTE je Ziel.
gleich "Methode, virtuell, Konstruktor, Interface" 'type K = class { v: M; fn Create(x: M) { self.v := x; } fn mm(x: M): int64 { return x as int64; } virtual fn vm(x: M): int64 { return x as int64; } fn hol(): Km { return 3 as Km; } };
type I = interface { fn q(x: M): int64; }; type Q = class implements I { fn q(x: M): int64 { return x as int64; } };
fn main(): int64 { var a: Km := 2; var k: K := new K(a); PrintLn(k.v as int64); PrintLn(k.mm(a)); PrintLn(k.vm(a)); var m: M := k.hol(); PrintLn(m as int64); var i: I := new Q(); PrintLn(i.q(a)); return 0; }' \
  "2000 2000 2000 3000 2000" "$ALLE"
gleich "Array-Element: schreiben, push, Literal, global, Feld, 2D" 'con CK: Km := 3; var k: Km := 4; var g: [2]M; var gc: [2]M := [CK, 1]; var gd: [2]M := [k, 1];
type S = struct { a: [2]M; };
fn f(a: [2]M): int64 { return a[1] as int64; }
fn main(): int64 { var a: Km := 2; var xs: [2]M; xs[0] := a; PrintLn(xs[0] as int64); var ys: [2]M := [a, 7]; PrintLn(ys[0] as int64); g[0] := a; PrintLn(g[0] as int64); PrintLn(gc[0] as int64); PrintLn(gd[0] as int64); var q: Km := xs[0]; PrintLn(q as int64); var d: array<M>; d.push(a); PrintLn(d[0] as int64); var s: S; s.a[1] := a; PrintLn(s.a[1] as int64); xs[1] := a; PrintLn(f(xs)); var z: [2][2]M; z[1][1] := a; PrintLn(z[1][1] as int64); xs[0] += a; PrintLn(xs[0] as int64); return 0; }' \
  "2000 2000 2000 3000 4000 2 2000 2000 2000 2000 4000" "$ALLE"
gleich "Tupel" 'fn t(): (M, Km) { var a: Km := 2; return (a, 500 as M); }
fn main(): int64 { var p, r := t(); PrintLn(p as int64); PrintLn(r); var q: Km := p; PrintLn(q); return 0; }' "2000 0.500000 2.000000" "$ALLE"
gleich "Typargument" 'fn gib<T>(x: T): int64 { var t: T := x; return t as int64; } fn idf<T>(x: T): T { return x; }
fn main(): int64 { var a: Km := 2; PrintLn(gib<M>(a)); PrintLn(gib<Km>(a)); var m: M := idf<Km>(a); PrintLn(m as int64); PrintLn(gib<M>(5)); return 0; }' \
  "2000 2 2000 5" "$ALLE"
gleich "fn-Typ: Local, Parameter, Zuweisung, Rueckgabe" 'fn d(x: M): M { return x; } fn e(x: M): Km { return x; }
fn app(f: fn(M): M, v: Km): int64 { var r: M := f(v); return r as int64; }
fn main(): int64 { var a: Km := 2; var f: fn(M): M := d; var r: M := f(a); PrintLn(r as int64); r := f(3); PrintLn(r as int64); PrintLn(app(d, a)); PrintLn(app(f, a)); var g: fn(M): Km := e; var k: Km := g(a); PrintLn(k as int64); f := d; var h: fn(M): M := f; r := h(a); PrintLn(r as int64); return 0; }' \
  "2000 3 2000 2000 2 2000" "$ALLE"

# Gleiche Namen: die Deklaration zaehlt, nicht der Name; ein fn-Local nimmt seinen fn-Typ.
printf 'unit u.ka;\npub type K = class { fn f(x: int64): int64 { return x + 1; } };\n' > "$TMP/u_ka.lyx"; mkdir -p "$TMP/u"; mv "$TMP/u_ka.lyx" "$TMP/u/ka.lyx"
printf '%s\n' 'import u.ka;' "$H" 'fn d(x: M): M { return x; }
fn f2(x: M): int64 { return x as int64; }
type J = class { fn m(x: M): int64 { return x as int64; } }; type N = class { fn m(x: Km): int64 { return x as int64; } };
type G = class { fn g(x: M): M { return x; } };
fn h(x: f64): f64 { return x; }
fn main(): int64 { var a: Km := 2; var f: fn(M): M := d; var k: K := new K(); PrintLn(k.f(3)); PrintLn(f2(a));
  var j: J := new J(); var n: N := new N(); PrintLn(j.m(a)); PrintLn(n.m(a));
  var g: fn(f64): f64 := h; var r: Km := g(2.0); PrintLn(r as int64); return 0; }' > "$TMP/kn.lyx"
ziele_lauf "$TMP/kn.lyx" --std-path="$ROOT" -I "$TMP"
for z in $ALLE; do eval "o=\$OUT_$z"; [ "$(echo $o)" = "4 2000 2000 2 2" ] && pass "$z: gleiche Namen, Deklaration zaehlt" || fail "$z: Namen [$(echo $o)]"; done

gleich "for-in und pop" 'fn main(): int64 { var xs: [2]Km; xs[0] := 2; xs[1] := 2; var a: M := 0; for x in xs { a := x; PrintLn(a as int64); } var d: array<Km>; var k: Km := 2; d.push(k); d.push(k); a := pop(d); PrintLn(a as int64); a := d.pop(); PrintLn(a as int64); return 0; }' \
  "2000 2000 2000 2000" "$ALLE"

# Importierte Signaturen: Funktion, Methode, Struct-/Klassenfeld, Array, Tupel.
printf 'unit u.z;\nimport u.e5;\npub type S = struct { a: [2]Km; k: Km; };\npub type G = class { a: [2]Km; fn get(): Km { return 2 as Km; } };\npub fn ff(x: M): int64 { return x as int64; }\npub fn gk(): Km { return 2 as Km; }\npub fn arr(x: [2]Km): int64 { return x[0] as int64; }\npub fn tup(): (M, int64) { var a: Km := 2; return (a, 1); }\npub fn mk(): [2]Km { var a: [2]Km; a[0] := 2; return a; }\n' > "$TMP/u/z.lyx"
printf '%s\n' 'import u.e5;' 'import u.z;' 'fn main(): int64 { var a: Km := 2; PrintLn(ff(a)); var m: M := gk(); PrintLn(m as int64); var s: S; s.a[0] := a; var n: M := s.a[0]; PrintLn(n as int64); s.k := gk(); n := s.k; PrintLn(n as int64);
  var g: G := new G(); g.a[0] := a; n := g.a[0]; PrintLn(n as int64); n := g.get(); PrintLn(n as int64); var t: [2]Km; t[0] := a; PrintLn(arr(t)); g.a[1] := t[0]; n := g.a[1]; PrintLn(n as int64); var p, q := tup(); PrintLn(p as int64); var r: [2]Km := mk(); n := r[0]; PrintLn(n as int64); return 0; }' > "$TMP/x.lyx"
ziele_lauf "$TMP/x.lyx" --std-path="$ROOT" -I "$TMP"
for z in $ALLE; do eval "o=\$OUT_$z"; [ "$(echo $o)" = "2000 2000 2000 2000 2000 2000 2 2000 2000 2000" ] && pass "$z: importierte Signaturen" || fail "$z: importierte Signaturen [$(echo $o)]"; done

# `var` ohne Typ verlaere die Einheit: abgewiesen wie `var y := x` (alle Ziele).
for q in 'xs[0]' 'g()' 'k.h()' 's.k' 'pop(d)' 'd.pop()'; do
  printf '%s\n' "$H" 'type K = class { fn h(): Km { return 2 as Km; } }; type S = struct { k: Km; }; fn g(): Km { return 2 as Km; }' \
    "fn main(): int64 { var xs: [2]Km; var d: array<Km>; var k: K := new K(); var s: S; var y := $q; return 0; }" > "$TMP/v.lyx"
  "$LYXC" "$TMP/v.lyx" -o "$TMP/v.x86" > "$TMP/l" 2>&1; rc=$?
  [ $rc != 0 ] && grep -q "dimensionslosen Typ" "$TMP/l" && pass "var ohne Typ aus $q abgewiesen" || fail "var aus $q rc $rc"
done

laut "match-Wert unbekannter Art" 'fn main(): int64 { var i: int64 := 1; var n: M := match i { case 1 => 2.5 case _ => 1.5 }; return 0; }'
laut "Einheit durch Builtin verloren" 'fn main(): int64 { var a: Km := 2; var m: M := peekf64(@a); return 0; }'
laut "Funktionswert ohne passenden fn-Typ" 'fn d(x: M): M { return x; } fn main(): int64 { var f := d; return 0; }'
laut "fn-Typ mit anderer Einheit" 'fn d(x: M): M { return x; } fn main(): int64 { var f: fn(Km): M := d; return 0; }'
gleich "fn-Variable kopiert (#4113)" 'fn d(x: M): M { return x; } fn main(): int64 { var f: fn(M): M := d; var g := f; var a: Km := 2; PrintLn(g(a) as int64); return 0; }' "2000" "$ALLE"
gleich "Methodenwert (#4125)" 'type K = class { fn m(x: M): M { return x; } }; fn main(): int64 { var k: K := new K(); var f := k.m; var a: Km := 2; PrintLn(f(a) as int64); return 0; }' "2000" "$ALLE"
gleich "fn-Feld mit Einheit (#4113)" 'type S = struct { h: fn(M): M; }; fn d(x: M): M { return x; } fn main(): int64 { var s: S; s.h := d; var a: Km := 2; PrintLn(s.h(a) as int64); return 0; }' "2000" "$ALLE"
mkdir -p "$TMP/u"
printf 'unit u.einh;\npub dim L;\npub utype M: L = 1;\npub utype Km: L = 1000;\n' > "$TMP/u/einh.lyx"
printf 'unit u.glob;\nimport u.einh;\npub var gm: Km := 2;\n' > "$TMP/u/glob.lyx"
printf 'import u.glob;\nfn main(): int64 { var m: M := gm; return (m as int64) / 100; }\n' > "$TMP/n.lyx"
for t in $IR; do   # #4113: seit der Freigabe rechnet die importierte Modulvariable um (2 Km = 2000 M)
  [ $t = arm64 ] && q="$QEMU_ARM64" || q="$QEMU_RISCV64"
  rm -f "$TMP/ng.$t"; "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -I "$TMP" --target=$t -o "$TMP/ng.$t" > "$TMP/l" 2>&1
  $q "$TMP/ng.$t" > /dev/null 2>&1; rc=$?
  [ $rc = 20 ] && pass "$t: importierte utype-Modulvariable" || fail "$t: importierte Modulvariable rc $rc"
done
# wasm32: Umrechnung am Rueckgabewert (FloatToStr gibt es dort nicht).
NODE="$(command -v node || command -v nodejs)"
[ -n "$NODE" ] || { echo "FAIL node fehlt -- NICHT gemessen"; exit 1; }
printf '%s\n' "$H" 'type K = class { fn m(x: M): int64 { return x as int64; } }; fn t(): (M, int64) { var a: Km := 2; return (a, 1); }' \
  'fn main(): int64 { var a: Km := 2; var k: K := new K(); var xs: [2]M; xs[0] := a; var p, q := t(); return k.m(a) + (xs[0] as int64) * 10 + (p as int64) * 100 ; }' > "$TMP/wm.lyx"
"$LYXC" "$TMP/wm.lyx" --std-path="$ROOT" --target=wasm32 -o "$TMP/wm.wasm" > "$TMP/l" 2>&1
o="$(cd "$TMP" && "$NODE" -e 'const m=new WebAssembly.Module(require("fs").readFileSync("wm.wasm"));console.log(String(new WebAssembly.Instance(m,{env:{write(){},random(){return 0},exit(){}}}).exports.main()))' 2>&1)"
[ "$o" = 222000 ] && pass "wasm32: Methode, Element, Tupel (222000; fn-Werte kennt wasm32 nicht)" || fail "wasm32 Stellen: [$o] $(head -c 200 "$TMP/l")"
printf '%s\n' "$H" 'utype W: L = 1 wraps 0..99;' 'var g: Km := 2;' 'fn main(): int64 { var a: Km := 2; var b: M := a; var c: M := g + b; var i: int64 := 362; var w: W := i as W; return (c as int64) + (w as int64); }' > "$TMP/ws.lyx"
"$LYXC" "$TMP/ws.lyx" --std-path="$ROOT" --target=wasm32 -o "$TMP/ws.wasm" > "$TMP/l" 2>&1
o="$(cd "$TMP" && "$NODE" -e 'const m=new WebAssembly.Module(require("fs").readFileSync("ws.wasm"));console.log(String(new WebAssembly.Instance(m,{env:{write(){},random(){return 0},exit(){}}}).exports.main()))' 2>&1)"
[ "$o" = 4062 ] && pass "wasm32: Umrechnung + wraps (4062)" || fail "wasm32: [$o]"

[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
