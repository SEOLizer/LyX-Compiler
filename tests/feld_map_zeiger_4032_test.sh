#!/usr/bin/env bash
# tests/feld_map_zeiger_4032_test.sh -- #4032: Formen um Feld-Argumente, Map-Felder und ^T,
# die still falsch liefen (Funktionswert, Wurf, `k.m()^[i]`, `h.p^[i]`, `(@f) as ^f32`,
# `(@f) as int64` auf IR-Zielen, `s := p` im Lambda) oder mit falscher Meldung abwiesen
# (`delete o.m[k]`, `return @global` in einer Unit, `^T[N]` aus anderer Unit). Werte gemessen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP"
FAIL=0
# lauf NAME ERWARTET: NAME.lyx auf allen Zielen uebersetzen und die Ausgabe vergleichen.
lauf() { local z q got
  for z in x86_64 arm64 riscv64; do
    q=""; [ $z = arm64 ] && q="${QEMU_ARM64:-false}"; [ $z = riscv64 ] && q="${QEMU_RISCV64:-false}"
    if [ -n "$q" ] && ! command -v "$q" >/dev/null 2>&1; then echo "SKIP $1 $z"; continue; fi
    if ! "$LYXC" "$1.lyx" -I . --std-path="$ROOT" --target=$z -o "$1.bin" >"$1.err" 2>&1; then
      echo "FAIL $1 $z baut nicht: $(grep -m1 -i error "$1.err")"; FAIL=1; continue; fi
    got="$($q "./$1.bin" 2>&1)"
    if [ "$got" = "$2" ]; then echo "PASS $1 $z"; else echo "FAIL $1 $z: '$got' statt '$2'"; FAIL=1; fi
  done; }
# nein NAME MELDUNG: muss mit dieser Meldung abgewiesen werden.
nein() { if "$LYXC" "$1.lyx" -I . --std-path="$ROOT" -o "$1.bin" >"$1.err" 2>&1; then echo "FAIL $1 angenommen"; FAIL=1
  elif grep -qF "$2" "$1.err"; then echo "PASS $1 abgewiesen"; else echo "FAIL $1: $(grep -m1 -i error "$1.err")"; FAIL=1; fi; }

H='type H = struct { a: int64[4]; };'
printf '%s\nfn f(x: int64[4]): int64 { return x[0]; }\nfn main(): int64 { var h: H; var p: fn(int64[4]): int64 := f; return p(h.a); }\n' "$H" > fnptr.lyx
nein fnptr 'Aufrufziel ist hier nicht geprueft'
printf '%s\ntype S = struct { cb: fn(int64[4]): int64; };\nfn f(x: int64[4]): int64 { return x[0]; }\nfn main(): int64 { var h: H; var s: S; s.cb := f; return s.cb(h.a); }\n' "$H" > fnfeld.lyx
nein fnfeld 'Aufrufziel ist hier nicht geprueft'
printf '%s\nfn wirf() { throw 1; }\nfn f(x: int64[4]) { x[0] := 5; wirf(); }\nfn main(): int64 { var h: H; try { f(h.a); } catch (e: int64) { PrintInt(e); } return 0; }\n' "$H" > wurf.lyx
nein wurf 'kann werfen'
# Gegenseite: wer nur liest, darf werfen; wer schreibt und nichts Unbekanntes ruft, geht durch.
printf '%s\nfn l(x: int64[4]) { if (x[0] == 0) { throw 1; } }\nfn s(x: int64[4]) { x[0] := 5; PrintInt(len(x)); }\nfn main(): int64 { var h: H; try { l(h.a); } catch (e: int64) { PrintInt(e); } s(h.a); PrintInt(h.a[0]); return 0; }\n' "$H" > werfok.lyx
lauf werfok 145

printf 'type O = struct { m: Map<int64,int64>; };\ntype K = class { m: Map<pchar,int64>; fn d(k: pchar) { delete self.m[k]; } };\nfn main(): int64 { var o: O; o.m := {1: 2, 3: 4}; delete o.m[1]; PrintInt(len(o.m)); PrintInt(o.m[3]); var k: K := new K(); k.m := {"a"c: 2, "b"c: 4}; k.d("a"c); delete k.m["zz"c]; PrintInt(len(k.m)); PrintInt(k.m["b"c]); return 0; }\n' > del.lyx
lauf del 1414
printf 'type O = struct { m: Map<int64,int64>; };\nfn main(): int64 { var o: O; delete o.m[1]; return 0; }\n' > delnull.lyx
for_nil="$("$LYXC" delnull.lyx --std-path="$ROOT" -o delnull.bin >/dev/null 2>&1; ./delnull.bin 2>&1)"
[ "$for_nil" = "Map-Feld nicht initialisiert" ] && echo "PASS delete ohne Map" || { echo "FAIL delete ohne Map: '$for_nil'"; FAIL=1; }
printf 'type O = struct { m: Map<int64,int64>; };\nfn main(): int64 { var o: O; o.m := {1: 2, 3: 4}; for k, v in o.m { PrintInt(k); PrintInt(v); } return 0; }\n' > fuer.lyx
lauf fuer 1234

printf 'unit pu;\npub type H = struct { p: ^int64[4]; };\npub var ga: int64[4];\nvar v: int64 := 3;\nvar pv: ^int64;\npub fn get(): ^int64[4] { ga[2] := 33; return @ga; }\npub type K = class { fn m(): ^int64[4] { ga[1] := 11; return @ga; } };\npub fn zz(): ^^int64 { pv := @v; return @pv; }\npub fn eins(): ^int64 { return @v; }\n' > pu.lyx
printf 'import pu;\nfn main(): int64 { var p: ^int64[4] := get(); PrintInt(p^[2]); PrintInt(get()^[2]); var h: H; h.p := get(); h.p^[2] := 4; PrintInt(h.p^[2]); var k: K := new K(); PrintInt(k.m()^[1]); var q: ^int64[4] := k.m(); PrintInt(q^[1]); var z: ^^int64 := zz(); z^^ := 8; PrintInt(z^^); PrintInt(eins()^); return 0; }\n' > fremd.lyx
lauf fremd 33334111188
printf 'import pu;\nfn main(): int64 { var p: ^int64[5] := get(); return 0; }\n' > laenge.lyx
nein laenge 'Zeigertyp passt nicht'
printf 'unit ng;\npub var f: f64 := 1.0;\nfn g(): int64 { var p: ^int64 := @f; return p^; }\n' > ng.lyx
printf 'import ng;\nfn main(): int64 { return 0; }\n' > ngm.lyx
nein ngm 'Zeigertyp passt nicht'

printf 'var ga: int64[4]; var gf: f64 := 2.5; var gi: int32 := 7;\ntype K = class { fn m(): ^int64[4] { ga[1] := 11; return @ga; } fn d(): ^f64 { return @gf; } fn i(): ^int32 { return (@gi) as ^int32; } };\nfn main(): int64 { var k: K := new K(); PrintInt(k.m()^[1]); k.m()^[2] := 3; PrintInt(ga[2]); k.d()^ := 3.5; PrintFloat(k.d()^); k.i()^ := 9; PrintInt(k.i()^); return 0; }\n' > meth.lyx
lauf meth 1133.5000009
printf 'fn main(): int64 { var x: int64 := 5; PrintInt(x^[1]); return 0; }\n' > xor.lyx
nein xor 'kein Zeiger sichtbar'

printf 'fn main(): int64 { var f: f32 := 1.5; var p: ^f32 := (@f) as ^f32; PrintFloat(p^ as f64); return 0; }\n' > f32.lyx
nein f32 'haelt ihren Wert als f64'
# #4046: ebenso f16/bf16 und als Modulvariable oder Parameter.
for t in f32 f16 bf16; do
  printf 'var g: %s := 1.5;\nfn main(): int64 { var p: ^%s := (@g) as ^%s; return 0; }\n' $t $t $t > f32g.lyx
  nein f32g 'haelt ihren Wert als f64'
  printf 'fn k(f: %s): int64 { var p: ^%s := (@f) as ^%s; return 0; }\nfn main(): int64 { return k(1.5); }\n' $t $t $t > f32p.lyx
  nein f32p 'haelt ihren Wert als f64'
done
printf 'fn main(): int64 { var f: f64 := 1.5; var a: int64 := (@f) as int64; var p: ^f64 := (@f) as ^f64; PrintFloat(peekf64(a)); PrintFloat(p^); return 0; }\n' > adr.lyx
lauf adr 1.5000001.500000

printf 'type S = struct { a: int64; b: int64; };\nfn main(): int64 { var s: S; var p: S; p.b := 33; var g := fn () { s := p; }; g(); PrintInt(s.b); return 0; }\n' > lam.lyx
lauf lam 33
# Alias, Methoden, Modulvariable, Konstruktor, f[i](..), importierte Methode/Feld.
printf '%s\ntype C = class { a: int64[4]; };\nvar gc: C;\nfn f(x: int64[4]) { x[0] := 5; gc.a[1] := 6; }\nfn main(): int64 { var c: C := new C(); gc := c; f(c.a); return 0; }\n' "$H" > alias.lyx
nein alias 'dasselbe Feld auch auf anderem Weg'
cat > meth2.lyx <<'LYX'
type H = struct { a: int64[4]; };
type R = struct { a: int64; };
type C = class { k: int64; fn s(x: int64[4]): int64 { x[0] := x[0] + self.k; return len(x); } };
type G<T> = class { fn s(x: int64[4]) { x[0] := 7; } };
var gh: H;
fn f(x: int64[4]) { var r: R; r.a := 6; x[0] := 3; }
fn fib(n: int64): int64 { if (n < 2) { return n; } return fib(n - 1) + fib(n - 2); }
fn r(x: int64[4]) { x[0] := fib(5); }
fn main(): int64 { var h: H; h.a[0] := 1; var c: C := new C(); c.k := 10; PrintInt(c.s(h.a)); PrintInt(h.a[0]); f(gh.a); PrintInt(gh.a[0]);
  r(h.a); PrintInt(h.a[0]); var g: G<int64> := new G<int64>(); g.s(h.a); PrintInt(h.a[0]); return 0; }
LYX
lauf meth2 411357
printf '%s\ntype C = class { a: int64[4]; fn s(x: int64[4]) { x[0] := 1; } };\nfn main(): int64 { var c: C := new C(); c.s(c.a); return 0; }\n' "$H" > selbst.lyx
nein selbst 'dasselbe Objekt'
printf '%s\ntype C = class { v: int64; fn Create(x: int64[4]) { self.v := x[0]; } };\nfn main(): int64 { var h: H; var c: C := new C(h.a); return 0; }\n' "$H" > neu.lyx
nein neu 'Aufrufziel ist hier nicht geprueft'
printf '%s\nfn f(x: int64[4]): int64 { return x[0]; }\nfn main(): int64 { var h: H; var fs: array<fn(int64[4]): int64>; push(fs, f); return fs[0](h.a); }\n' "$H" > elem.lyx
nein elem 'Aufrufziel ist hier nicht geprueft'
printf 'unit ib;\npub type H = struct { a: int64[4]; cb: fn(int64[4]): int64; t: fn(int64): int64; };\npub type K = class { fn s(x: int64[4]): int64 { x[0] := 5; return x[0]; } };\n' > ib.lyx
printf 'import ib;\nfn main(): int64 { var k: K := new K(); var h: H; var r: int64 := k.s(h.a); PrintInt(r + h.a[0]); return 0; }\n' > imeth.lyx
lauf imeth 10   # #4111: Feld einer importierten Unit, mit Rueckschreiben
printf 'import ib;\nfn main(): int64 { var h: H; return h.cb(h.a); }\n' > ifeld.lyx
nein ifeld 'Aufrufziel ist hier nicht geprueft'
printf 'import ib;\nfn q(x: fn(int64): int64): int64 { return 1; }\nfn main(): int64 { var h: H; var p: fn(fn(int64): int64): int64 := q; PrintInt(p(h.t)); return 0; }\n' > ifn.lyx
lauf ifn 1

# ^T ueber eine dritte Unit, ^^f64/^^S, delete in Schleifen auf eine ANDERE Map.
printf 'unit d3;\npub type P = struct { a: int64; b: int64; };\n' > d3.lyx
printf 'unit mid;\nimport d3;\npub var gp: P;\npub fn gib(): ^P { gp.b := 44; return @gp; }\n' > mid.lyx
printf 'import mid;\nfn main(): int64 { PrintInt(gib()^.b); var p: ^P := gib(); p^.b := 9; PrintInt(p^.b); return 0; }\n' > dritt.lyx
lauf dritt 449
printf 'type S = struct { a: int64; b: int64; };\nfn main(): int64 { var f: f64 := 1.5; var fp: ^f64 := @f; var fq: ^^f64 := @fp; fq^^ := 2.5; PrintFloat(f); var s: S; var sp: ^S := @s; var sq: ^^S := @sp; sq^^.b := 4; PrintInt(s.b); return 0; }\n' > zz2.lyx
lauf zz2 2.5000004
printf 'type O = struct { m: Map<int64,int64>; n: Map<int64,int64>; };\nfn main(): int64 { var o: O; o.m := {1: 2}; o.n := {1: 3, 4: 5}; for k, v in o.m { delete o.n[k]; } PrintInt(len(o.n)); return 0; }\n' > dl1.lyx
lauf dl1 1
exit $FAIL
