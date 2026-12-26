#!/usr/bin/env bash
# tests/utype_reste_4042_test.sh -- #4042: Reste zu utype/f64 aus #4011/#4019.
# Gemessen werden WERTE je Ziel (x86-64, arm64, riscv64 unter qemu).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/u"
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
H='dim L; dim T;
utype M: L = 1;
utype Km: L = 1000;
utype Sek: T = 1;'
ZIELE_ALLE="x86"
. "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib/qemu.sh"
[ -n "$QEMU_ARM64" ] && ZIELE_ALLE="$ZIELE_ALLE arm64"
[ -n "$QEMU_RISCV64" ] && ZIELE_ALLE="$ZIELE_ALLE riscv64"
bau() { # ziel
  local a=""; [ "$1" = arm64 ] && a=--target=linux-arm64; [ "$1" = riscv64 ] && a=--target=linux-riscv64
  rm -f "$TMP/g"; "$LYXC" "$TMP/g.lyx" --std-path="$ROOT" -I "$TMP" $a -o "$TMP/g" > "$TMP/l" 2>&1
}
wert() { # name, ziele, quelle, erwartet
  local z q o
  printf '%s\n' "$3" > "$TMP/g.lyx"
  for z in $2; do
    case " $ZIELE_ALLE " in *" $z "*) ;; *) continue;; esac
    q=""; [ "$z" = arm64 ] && q=$QEMU_ARM64; [ "$z" = riscv64 ] && q=$QEMU_RISCV64
    bau "$z"
    if [ -x "$TMP/g" ]; then o="$(echo $( (ulimit -v 4000000; timeout 20 $q "$TMP/g") 2>&1))"; else o="$(grep -i error "$TMP/l" | head -2)"; fi
    [ "$o" = "$4" ] && pass "$z: $1" || fail "$z: $1 -- [$o] statt [$4]"
  done
}
laut() { # name, quelle, meldung
  printf '%s\n' "$2" > "$TMP/g.lyx"; bau x86; local rc=$?
  [ $rc != 0 ] && grep -qE "$3" "$TMP/l" && [ ! -e "$TMP/g" ] && pass "weist ab: $1" || fail "$1 rc $rc: $(head -3 "$TMP/l")"
}
# #4113: die fn-Typ-Flusspruefung steht auch auf dem IR-Weg.
lautIr() { # name, quelle, meldung
  laut "$@"; local t
  for t in arm64 riscv64; do
    printf '%s\n' "$2" > "$TMP/g.lyx"; bau $t; local rc=$?
    # der IR-Weg meldet `var f := d` und UFCS mit eigenem Wortlaut
    [ $rc != 0 ] && grep -qE "$3|utype als Wert|Methode nicht aufloesbar" "$TMP/l" && [ ! -e "$TMP/g" ] && pass "$t weist ab: $1" || fail "$t: $1 rc $rc: $(head -3 "$TMP/l")"
  done
}

# utype-con neben Variable
wert "con + Variable" "x86 arm64 riscv64" "$H"'
con C: Km := 2.5;
fn main(): int64 { var c: Km := 1; var d: Km := C + c; PrintLn(d); return 0; }' "3.500000"
# x86: die IR-Ziele weisen Element/Rueckgabe mit Faktor ab (#3894)
wert "con, Feld, Aufruf, Element, += " "x86" "$H"'
con C: Km := 2.5;
type S = struct { k: Km; };
fn f(): Km { var r: Km := 3; return r; }
fn main(): int64 { var c: Km := 1; var e: M := c + C; PrintLn(e); var s: S; s.k := 2; e := s.k + c; PrintLn(e); e := f() + c; PrintLn(e); e := -C + c; PrintLn(e); var a: Km := 2; var xs: [2]M; xs[0] := 1; xs[0] += a; PrintLn(xs[0]); xs[0] -= a; PrintLn(xs[0]); return 0; }' \
  "3500.000000 3000.000000 4000.000000 -1500.000000 2001.000000 1.000000"
laut "con anderer Dimension" "$H"'
con C: Sek := 2;
fn main(): int64 { var c: Km := 1; var d: Km := C + c; return 0; }' "verschiedener Dimension"
laut "Element + Zahl mit Einheit anderer Dimension" "$H"'
fn main(): int64 { var s: Sek := 1; var xs: [2]M; xs[0] += s; return 0; }' "verschiedener Dimension"

# Ganzzahlkonstante an f64 einer freien importierten Funktion
printf 'unit u.b;\npub fn ff(x: f64): f64 { return x; }\npub fn mix(a: int64, x: f64, b: int64, y: f64, c: int64, d: int64, e: int64, z: f64): f64 { return x*1000.0 + y*100.0 + z + (a+b+c+d+e) as f64; }\npub fn f32f(x: f32): f64 { return x as f64; }\npub fn df(x: f64 = 2.0): f64 { return x; }\npub con CN: int64 := 9;\n' > "$TMP/u/b.lyx"
wert "Konstante an importiertes f64" "x86 arm64 riscv64" 'import u.b;
con N: int64 := 4;
fn main(): int64 { PrintLn(ff(3)); PrintLn(ff(-3)); PrintLn(ff(N)); PrintLn(ff(CN)); PrintLn(mix(1,2,3,4,5,6,7,8)); PrintLn(f32f(3)); PrintLn(df(5)); return 0; }' \
  "3.000000 -3.000000 4.000000 9.000000 2430.000000 3.000000 5.000000"
laut "int-Variable an importiertes f64 (wie lokal)" 'import u.b;
fn main(): int64 { var i: int64 := 1; PrintLn(ff(i)); return 0; }' "falschem Typ"

# p^ auf ^Km: lesen, schreiben (rechnet um), Parameter, Feld, ^^Km
wert "p^ auf ^utype" "x86 arm64 riscv64" "$H"'
type S = struct { p: ^Km; };
fn g(q: ^Km): int64 { PrintLn(q^); q^ := 9; return 0; }
fn main(): int64 { var a: Km := 2; var p: ^Km := @a; var s: S; s.p := p; g(p); var m: M := s.p^; PrintLn(m); var w: M := 500; p^ := w; PrintLn(a); var pp: ^^Km := @p; var d: M := pp^^ + a; PrintLn(d); return 0; }' \
  "2.000000 9000.000000 0.500000 1000.000000"
wert "^Km ohne Dereferenz" "x86 arm64 riscv64" "$H"'
type S = struct { p: ^Km; };
fn main(): int64 { var p: ^Km := null; var s: S; s.p := p; PrintLn(1); return 0; }' "1"
laut "@Km an ^M" "$H"'
fn main(): int64 { var a: Km := 2; var p: ^M := @a; return 0; }' "Zeigertyp passt nicht"
laut "^Km an Parameter ^M" "$H"'
fn g(q: ^M) { }
fn main(): int64 { var a: Km := 2; var p: ^Km := @a; g(p); return 0; }' "Zeigertyp passt nicht"
laut "p^ in andere Dimension" "$H"'
fn main(): int64 { var a: Km := 2; var p: ^Km := @a; var s: Sek := p^; return 0; }' "Dimensionsgrenzen"

wert "PrintLn mit p^ links in der Rechnung" "x86 arm64 riscv64" 'fn main(): int64 { var i: int64 := 2; var p: ^int64 := @i; PrintLn(p^ + 1); PrintLn(p^ * p^ - 1); PrintLn(-p^); var f: f64 := 1.5; var r: ^f64 := @f; PrintLn(r^ + 1.0); var x: ^uint8 := (@i) as ^uint8; PrintLn(x^ - 3); PrintLn((i as int32) + 1); return 0; }' \
  "3 3 -2 2.500000 -1 3"

# globales @redundant: eine verfaelschte Kopie wird ueberstimmt (A, B bei +4096, C bei +8192)
wert "globales @redundant ueberstimmt eine Kopie" "x86 arm64 riscv64" '@redundant var g: int64 := 5;
@redundant var h: int64;
var tmr_korrigiert_zaehler: int64 := 0;
fn lies(): int64 { return g; }
fn main(): int64 { PrintLn(g); PrintLn(h); g := 7; g += 1; PrintLn(lies()); var a: int64 := (@g) as int64; poke64(a, 99); PrintLn(g); poke64(a + 4096, 99); PrintLn(lies()); poke64(a + 8192, 99); PrintLn(g); PrintLn(peek64(a + 8192)); h := 3; poke64(((@h) as int64) + 4096, 1); PrintLn(h); PrintLn(tmr_korrigiert_zaehler); return 0; }' "5 0 8 8 8 8 8 3 4"
printf 'unit u.r;\n@redundant pub var rg: int64 := 11;\npub fn kaputt() { poke64(((@rg) as int64) + 4096, 0); }\n' > "$TMP/u/r.lyx"
wert "globales @redundant ueber Units" "x86 arm64 riscv64" 'import u.r;
@redundant var m: int64 := 2;
fn main(): int64 { kaputt(); PrintLn(rg); PrintLn(m); rg := m + 1; PrintLn(rg); return 0; }' "11 2 3"
wert "globales @redundant ohne Mehrheit" "x86 arm64 riscv64" '@redundant var g: int64 := 5;
fn main(): int64 { var a: int64 := (@g) as int64; poke64(a, 1); poke64(a + 4096, 2); PrintLn(g); return 0; }' "lyxc: TMR ohne Mehrheit, alle drei Kopien verschieden"

# Alias auf utype, auch als Kette
wert "Alias auf utype" "x86 arm64 riscv64" "$H"'
type K2 = Km; type K3 = K2; con C: K2 := 2;
fn main(): int64 { var a: K2 := 2; var b: K3 := a; var m: M := b; PrintLn(m); m := C + a; PrintLn(m); var k: Km := a; PrintLn(k); return 0; }' "2000.000000 4000.000000 2.000000"
wert "Alias als Parameter und Rueckgabe" "x86" "$H"'
type K2 = Km; fn f(x: K2): K2 { PrintLn(x); return x; }
fn main(): int64 { var m: M := 3000; var r: M := f(m); PrintLn(r); return 0; }' "3.000000 3000.000000"
laut "Alias in andere Dimension" "$H"'
type K2 = Km; fn main(): int64 { var a: K2 := 2; var s: Sek := a; return 0; }' "Dimensionsgrenzen"
printf 'unit u.al;\npub dim L; pub dim T;\npub utype M: L = 1;\npub utype Km: L = 1000;\npub utype Sek: T = 1;\n' > "$TMP/u/al.lyx"
printf 'unit u.am;\nimport u.al;\npub type K2 = Km;\n' > "$TMP/u/am.lyx"
wert "Alias auf utype ueber Units" "x86 arm64 riscv64" 'import u.al;
import u.am;
fn main(): int64 { var a: K2 := 2; var m: M := a; PrintLn(m); return 0; }' "2000.000000"
laut "importierter Alias in andere Dimension" 'import u.al;
import u.am;
fn main(): int64 { var a: K2 := 2; var s: Sek := a; return 0; }' "Dimensionsgrenzen"

wert "fAbs/fFloor/fCeil/fRound behalten die Einheit" "x86 arm64 riscv64" "$H"'
fn main(): int64 { var a: Km := -2.5; var m: M := fAbs(a); PrintLn(m); m := fFloor(a); PrintLn(m); m := fCeil(a); PrintLn(m); m := fRound(fAbs(a)); PrintLn(m); return 0; }' \
  "2500.000000 -3000.000000 -2000.000000 2000.000000"
laut "fAbs in andere Dimension" "$H"'
fn main(): int64 { var a: Km := -2; var s: Sek := fAbs(a); return 0; }' "Dimensionsgrenzen"

D='dim L; dim T; dim V = L / T;
utype M: L = 1;
utype Sek: T = 1;
utype Ms: V = 1;'
wert "Weg / con-Zeit ist eine Geschwindigkeit" "x86 arm64 riscv64" "$D"'
con T0: Sek := 2;
fn main(): int64 { var l: M := 10; var v: Ms := l / T0; PrintLn(v); return 0; }' "5.000000"
laut "Weg / con-Zeit ist keine Laenge" "$D"'
con T0: Sek := 2;
fn main(): int64 { var l: M := 10; var m: M := l / T0; return 0; }' "Dimensionsgrenzen"
laut "Weg / Element-Zeit ist keine Laenge" "$D"'
fn main(): int64 { var l: M := 10; var t: [2]Sek; t[0] := 2; var m: M := l / t[0]; return 0; }' "Dimensionsgrenzen"
wert "fAbs an f64 bleibt gueltig" "x86 arm64 riscv64" "$H"'
fn main(): int64 { var a: Km := -2; var x: f64 := fAbs(a); PrintLn(x); PrintLn(fAbs(a) + 1.0); return 0; }' "2.000000 3.000000"
wert "p^ := v prueft wraps; @p^; ^K2 und ^Km" "x86 arm64 riscv64" "$H"'
type K2 = Km; utype W: L = 1 wraps 0..99;
fn main(): int64 { var w: W := 1; var p: ^W := @w; p^ := 362; PrintLn(w); var i: int64 := 105; p^ := i; PrintLn(w); var a: Km := 2; var q: ^K2 := @a; var r: ^Km := @q^; PrintLn(r^); return 0; }' \
  "62.000000 5.000000 2.000000"
wert "p^ := v prueft range" "x86 arm64 riscv64" "$H"'
utype G: L = 1 range 0..9;
fn main(): int64 { var g: G := 1; var q: ^G := @g; var i: int64 := 105; q^ := i; return 0; }' "unit value out of range"
wert "globales @redundant: @align, Laufzeit-Startwert, f64" "x86 arm64 riscv64" 'fn calc(): int64 { return 6; }
var z: int8 := 1;
@align(64) @redundant var g: int64 := 4;
@redundant var h: int64 := calc();
@redundant var f: f64 := 2.5;
fn main(): int64 { var r: int64 := ((@g) as int64) % 64; PrintLn(r); PrintLn(h); PrintLn(f); return 0; }' "0 6 2.500000"
printf 'unit u.s;\n' > "$TMP/u/s.lyx"; for i in $(seq 1 40); do echo "@redundant pub var v$i: int64 := $i;"; done >> "$TMP/u/s.lyx"
printf 'unit u.s2;\nimport u.s;\npub fn x(): int64 { return v40; }\n' > "$TMP/u/s2.lyx"
wert "40 globale @redundant, ueber zwei Wege importiert" "x86 arm64 riscv64" 'import u.s;
import u.s2;
fn main(): int64 { PrintLn(x()); v1 := 9; PrintLn(v1); return 0; }' "40 9"
laut "globales @redundant-Array" '@redundant var q: [4]int64;
fn main(): int64 { return 0; }' "Aggregate"
wert "eigener Alias V neben std.units, auch als fn-Typ" "x86" 'import std.units;
type V = int64;
fn main(): int64 { var f: fn(V): V := null; var k: V := 3; PrintLn(k); return 0; }' "3"

wert "Array gleicher Einheit zuweisen" "x86" "$H"'
fn main(): int64 { var xs: [2]M; var ys: [2]M; xs[0] := 4; ys := xs; var zs: [2]M := xs; PrintLn(ys[0]); PrintLn(zs[0]); return 0; }' "4.000000 4.000000"
wert "globales @redundant ueberstimmt eine verfaelschte Kopie" "arm64 riscv64" '@redundant var g: int64 := 7;
fn main(): int64 { poke64((@g) as int64, 99); PrintLn(g); poke64(((@g) as int64) + 4096, 98); PrintLn(g); return 0; }' "7 7"
printf 'unit u.r1;\n@redundant var g: int64 := 1;\npub fn g1(): int64 { return g; }\n' > "$TMP/u/r1.lyx"
printf 'unit u.r2;\n@redundant var g: int64 := 2;\npub fn g2(): int64 { return g; }\n' > "$TMP/u/r2.lyx"
wert "gleichnamige private @redundant zweier Units bleiben getrennt" "x86 arm64 riscv64" 'import u.r1;
import u.r2;
fn main(): int64 { PrintLn(g1()); PrintLn(g2()); return 0; }' "1 2"
wert "Weg in Km durch Minuten: Faktor der abgeleiteten Dimension" "x86" "$D"'
utype Km: L = 1000; utype Min: T = 60;
con T0: Min := 2;
fn main(): int64 { var l: Km := 6; var v: Ms := l / T0; PrintLn(v); var x: [2]Min; x[0] := 2; var w: Ms := l / x[0]; PrintLn(w); return 0; }' "50.000000 50.000000"

laut "fAbs(a) + fAbs(s)" "$D"'
fn main(): int64 { var a: M := 1; var s: Sek := 1; PrintLn(fAbs(a) + fAbs(s)); return 0; }' "verschiedener Dimension"
laut "con + con verschiedener Dimension" "$D"'
con C: M := 1;
con T0: Sek := 1;
fn main(): int64 { PrintLn(C + T0); return 0; }' "verschiedener Dimension"
laut "Element + Element verschiedener Dimension" "$D"'
fn main(): int64 { var xs: [2]M; var t: [2]Sek; PrintLn(xs[0] + t[0]); return 0; }' "verschiedener Dimension"
laut "con < Element verschiedener Dimension" "$D"'
con C: M := 1;
fn main(): int64 { var t: [2]Sek; if (C < t[0]) { return 1; } return 0; }' "verschiedener Dimension"

printf 'unit u.al;\npub type W = int64;\npub type S = pchar;\n' > "$TMP/u/al.lyx"
wert "PrintLn eines Alias-Typs (lokal, verschachtelt, importiert)" "arm64 riscv64" 'import u.al;
type V = int64;
type V2 = V;
type F = f64;
fn gib(): V2 { return 8; }
fn main(): int64 { var k: V := 3; PrintLn(k); var j: V2 := 4; PrintLn(j + 1); var w: W := 5; PrintLn(w); var s: S := "ho"c; PrintLn(s); var f: F := 1.5; PrintLn(f); PrintLn(gib()); return 0; }' "3 5 5 ho 1.500000 8"

printf 'unit u.km;\npub dim L;\npub utype M: L = 1;\npub utype Km: L = 1000;\n' > "$TMP/u/km.lyx"
printf 'unit u.pz;\nimport u.km;\nutype W: L = 1 wraps 0..99;\npub fn lies(): int64 { var a: Km := 2; var p: ^Km := @a; var m: M := p^; PrintLn(m); var n: int64 := 3; p^ := n; PrintLn(a); var q: ^Km := @p^; PrintLn(q^ + a); var w: W := 1; var r: ^W := @w; r^ := 362; PrintLn(w); return 0; }\n' > "$TMP/u/pz.lyx"
wert "p^ auf ^utype im Rumpf einer importierten Unit" "x86 arm64 riscv64" 'import u.pz;
fn main(): int64 { return lies(); }' "2000.000000 3.000000 6.000000 62.000000"
printf 'unit u.st;\npub type P = struct { x: int64; };\n' > "$TMP/u/st.lyx"
printf 'unit u.pz3;\nimport u.st;\npub fn lies(p: ^P): int64 { var q: P := p^; return 0; }\n' > "$TMP/u/pz3.lyx"
laut "p^ auf fremdes Struct in einer importierten Unit" 'import u.pz3;
fn main(): int64 { return 0; }' "nur Feldzugriff"

A="$H"'
utype S: T = 1;
type B = struct { f: [2]Km; };
fn sumM(a: [2]M): M { return a[0] + a[1]; }
fn sumK(a: [2]Km): Km { return a[0] + a[1]; }
fn roh(a: array) { }
fn gen<T2>(a: T2[]) { }
fn ret(): [2]M { var r: [2]M; return r; }'
wert "Arrays zweier Einheiten: Elemente rechnen um" "x86" "$A"'
fn main(): int64 { var xs: [2]M; var ys: [2]Km; xs[0] := 500; xs[1] := 500; ys[0] := 2; ys[1] := 3; PrintLn(sumM(xs)); PrintLn(sumK(ys)); ys[0] := xs[0]; xs[1] := ys[1]; PrintLn(ys[0]); PrintLn(xs[1]); var b: B; b.f := xs; var k: Km := b.f[0]; PrintLn(k); return 0; }' \
  "1000.000000 5.000000 0.500000 3000.000000 0.500000"
for st in 'ys := xs;' 'var zs: [2]Km := xs;' 'PrintLn(sumK(xs));' 'var f: f64[] := xs;' 'gen<int64>(xs);' 'ys := ret();' 'roh(xs);'; do
  laut "Array zweier Einheiten: $st" "$A"'
fn main(): int64 { var xs: [2]M; var ys: [2]Km; '"$st"' return 0; }' "Einheit"
done
for st in 'var ss: [2]S; var zs: [2]M := ss;' 'var zs: [2]M; var s: S := 1; zs[0] := s;' 'var b: B; var s: S := 1; b.f[0] := s;' 'var b: B; var ss: [2]S; b.f := ss;'; do
  laut "Array ueber Dimensionsgrenzen: $st" "$A"'
fn main(): int64 { '"$st"' return 0; }' "Einheit|Dimensionsgrenzen"
done
G="$H"'
utype S: T = 1;
fn id<T2>(x: T2): T2 { var y: T2 := x; return y; }
fn ueber<T3>(x: T3): T3 { return id<T3>(x); }'
wert "Einheit als Typargument rechnet Argument und Ergebnis um" "x86" "$G"'
fn main(): int64 { var m: M := 2500; var a: Km := 3; var k: Km := id<Km>(m); PrintLn(k); var b: M := id<M>(a); PrintLn(b); var x: M := id<Km>(m) + m; PrintLn(x); var c: M := ueber<Km>(m); PrintLn(c); return 0; }' \
  "2.500000 3000.000000 5000.000000 2500.000000"
laut "Typargument: Ergebnis ueber Dimensionsgrenzen" "$G"'
fn main(): int64 { var m: M := 2; var s: S := id<M>(m); return 0; }' "Dimensionsgrenzen"
laut "Typargument: Argument ueber Dimensionsgrenzen" "$G"'
fn main(): int64 { var s: S := 2; var m: M := id<M>(s); return 0; }' "Dimensionsgrenzen"
printf 'unit u.g;\npub fn gid<T>(x: T): T { return x; }\n' > "$TMP/u/g.lyx"
laut "Einheit als Typargument einer importierten Funktion" 'import u.g;
'"$H"'
fn main(): int64 { var m: M := 2; var k: Km := gid<Km>(m); return 0; }' "Typargument"


I="$G"'
fn add<A, B>(a: A, b: B): A { return a + b; }
fn conv<A, B>(a: A): B { return a; }
fn nest<A, B>(a: A): B { return conv<A, B>(a); }
fn plus<T4>(x: T4): T4 { return x + 1; }
fn loc<T4>(x: T4): S { var z: S := x; return z; }'
wert "Instanz mit zwei Einheiten einer Dimension" "x86" "$I"'
fn main(): int64 { var m: M := 2500; var b: Km := 3; PrintLn(add<M, Km>(m, b)); var k: Km := conv<M, Km>(m); PrintLn(k); return 0; }' \
  "5500.000000 2.500000"
for st in 'var s: S := conv<M, S>(m);' 'var s: S := nest<M, S>(m);' 'var x: int64 := conv<M, int64>(m);' 'var s: S := 1; PrintLn(add<M, S>(m, s));' 'var y: M := plus<M>(m);' 'var s: S := loc<M>(m);'; do
  laut "Instanzrumpf wird geprueft: $st" "$I"'
fn main(): int64 { var m: M := 2; '"$st"' return 0; }' "Dimension|Einheit"
done
laut "return ueber Dimensionsgrenzen" "$H"'
utype S: T = 1;
fn f(a: M): S { return a; }
fn main(): int64 { return 0; }' "Dimensionsgrenzen"

wert "Zwei Namen mit gleichem Faktor bleiben zuweisbar" "x86" 'dim L;
utype M: L = 1;
utype Me: L = 1;
fn main(): int64 { var xs: [2]M; var ys: [2]Me; xs[0] := 4; ys := xs; PrintLn(ys[0]); return 0; }' "4.000000"
printf 'unit u.ds;\npub dim L;\npub dim T;\npub utype M: L = 1;\npub utype Km: L = 1000;\npub utype S: T = 1;\n' > "$TMP/u/ds.lyx"
printf 'unit u.a1;\nimport u.ds;\npub fn sumK(a: [2]Km): Km { return a[0] + a[1]; }\npub fn retK(): [2]Km { var r: [2]Km; return r; }\n' > "$TMP/u/a1.lyx"
printf 'unit u.a2;\nimport u.ds;\npub fn f2(): int64 { var xs: [2]M; var ys: [2]Km; ys := xs; return 0; }\n' > "$TMP/u/a2.lyx"
printf 'unit u.a3;\nimport u.ds;\nfn conv<A, B>(a: A): B { return a; }\npub fn f3(): int64 { var m: M := 2; var s: S := conv<M, S>(m); return 0; }\n' > "$TMP/u/a3.lyx"
laut "gemischte Arrays ueber die Unit-Grenze: Argument" 'import u.ds;
import u.a1;
fn main(): int64 { var xs: [2]M; PrintLn(sumK(xs)); return 0; }' "Array-Element"
laut "gemischte Arrays ueber die Unit-Grenze: Rueckgabe" 'import u.ds;
import u.a1;
fn main(): int64 { var xs: [2]M := retK(); return 0; }' "Array-Element"
laut "gemischte Arrays im Rumpf einer importierten Unit" 'import u.a2;
fn main(): int64 { return f2(); }' "Array-Element"
laut "Typargument im Rumpf einer importierten Unit" 'import u.a3;
fn main(): int64 { return f3(); }' "Typargument"

wert "f64-Argumente durch fn-Typ (Local, Alias, Modulvariable, Parameter)" "x86 arm64 riscv64" 'type F = fn(f64): f64;
type G = fn(f64, f64, f64, f64, f64, f64, f64, f64): f64;
fn d(x: f64): f64 { return x + 0.5; }
fn acht(a: f64, b: f64, c: f64, d2: f64, e: f64, f: f64, g: f64, h: f64): f64 { return a + h; }
var gf: F;
fn p(f: fn(f64): f64): f64 { return f(7); }
fn pa(f: F): f64 { return f(8); }
fn main(): int64 {
  var f: fn(f64): f64 := d;
  var g: F := d;
  gf := d;
  var h: G := acht;
  PrintLn(f(3)); PrintLn(g(4)); PrintLn(gf(5)); PrintLn(f(f(6))); PrintLn(p(d)); PrintLn(pa(d)); PrintLn(h(1,2,3,4,5,6,7,8));
  var k: fn(f64): f64 := fn(x: f64): f64 { return x * 2.0; };
  PrintLn(k(9));
  return 0;
}
' "3.500000 4.500000 5.500000 7.000000 7.500000 8.500000 9.000000 18.000000"

# ---- fn-Typ, Funktion als Wert, Lambda-Parameter mit Einheiten
wert "Einheiten am fn-Typ: Wandlung am Aufruf" "x86 arm64 riscv64" 'dim L; dim T;
utype M: L = 1;
utype Km: L = 1000;
type F = fn(Km): M;
fn d(x: Km): M { return x; }
fn m(x: M): M { return x + x; }
fn neun(a: Km, b: Km, c: Km, d2: Km, e: Km, f: Km, g: Km, h: Km): M { return a + h; }
fn p(f: fn(Km): M, k: M): M { return f(k); }
fn pa(f: F): M { var k: M := 4000; return f(k); }
fn main(): int64 {
  var f: fn(Km): M := d;
  var g: F := d;
  var h: fn(Km, Km, Km, Km, Km, Km, Km, Km): M := neun;
  var k: M := 2000;
  PrintLn(f(k)); PrintLn(g(k)); PrintLn(p(d, k)); PrintLn(pa(d));
  var mm: fn(M): M := m; var km: Km := 1;
  PrintLn(mm(mm(km))); PrintLn(h(k,k,k,k,k,k,k,k));
  var r: Km := f(k); PrintLn(r);
  PrintLn(f(k) + km);
  var l: fn(Km): M := fn(x: Km): M { return x; };
  PrintLn(l(k));
  var z: int64 := 7;
  var cl: closure(Km): M := fn(x: Km): M { if (z > 0) { return x; } return x; };
  PrintLn(cl(k));
  var w: fn(Km): M := g; PrintLn(w(k));
  f := d; PrintLn(f(5));
  return 0;
}' "2000.000000 2000.000000 2000.000000 4000.000000 4000.000000 4000.000000 2.000000 3000.000000 2000.000000 2000.000000 2000.000000 5000.000000"
wert "gefangener Funktionswert mit Einheit" "x86 arm64 riscv64" 'dim L; dim T;
utype M: L = 1;
utype Km: L = 1000;
fn d(x: Km): M { return x; }
fn plain(x: f64): f64 { return x; }
fn main(): int64 { var f: fn(Km): M := d; var k: M := 3000; var g: closure(): int64 := fn(): int64 { PrintLn(f(k)); return 0; }; g(); return 0; }' "3000.000000"
FH='dim L; dim T;
utype M: L = 1;
utype Km: L = 1000;
utype S: T = 1;
type F = fn(Km): M;
fn d(x: Km): M { return x; }
fn plain(x: f64): f64 { return x; }'
lautIr "fn-Typ: fn main(): int64 { var f: fn(M): M := d; return 0;" "$FH"'
fn main(): int64 { var f: fn(M): M := d; return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ: fn main(): int64 { var f: fn(Km): M := plain; retu" "$FH"'
fn main(): int64 { var f: fn(Km): M := plain; return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ: fn main(): int64 { var f: fn(f64): f64 := d; retur" "$FH"'
fn main(): int64 { var f: fn(f64): f64 := d; return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ: fn main(): int64 { var f := d; return 0; }" "$FH"'
fn main(): int64 { var f := d; return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ: fn main(): int64 { var f: F := d; var g: fn(M): M " "$FH"'
fn main(): int64 { var f: F := d; var g: fn(M): M := f; return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ: fn main(): int64 { var f: F := d; f := plain; retu" "$FH"'
fn main(): int64 { var f: F := d; f := plain; return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ: fn p(f: F): int64 { return 0; }" "$FH"'
fn p(f: F): int64 { return 0; }
fn main(): int64 { return p(plain); }' "nicht dieselben Einheiten"
lautIr "fn-Typ: fn p(a: int64): int64 { PrintLn(a); return 0; }" "$FH"'
fn p(a: int64): int64 { PrintLn(a); return 0; }
fn main(): int64 { return p(d); }' "nicht dieselben Einheiten"
lautIr "fn-Typ: fn p(a: int64, f: F): int64 { return 0; }" "$FH"'
fn p(a: int64, f: F): int64 { return 0; }
fn main(): int64 { var k: int64 := 0; return k.p(plain); }' "nicht dieselben Einheiten"
lautIr "fn-Typ: fn main(): int64 { var f: F := d; var s: S := 1; v" "$FH"'
fn main(): int64 { var f: F := d; var s: S := 1; var m: M := f(s); return 0; }' "Dimensionsgrenzen"
lautIr "fn-Typ: fn main(): int64 { var f: F := d; var m: S := f(1)" "$FH"'
fn main(): int64 { var f: F := d; var m: S := f(1); return 0; }' "Dimensionsgrenzen"

wert "fn-Typ mit Einheit an Modulvariablen" "x86 arm64 riscv64" "$FH"'
var g: F := d;
var h: fn(Km): M;
fn main(): int64 { var k: M := 3000; h := d; PrintLn(g(k)); PrintLn(h(k)); return 0; }' "3000.000000 3000.000000"
laut "Modulvariable: utype-Funktion in fn(f64)" "$FH"'
var g: fn(f64): f64 := d;
fn main(): int64 { return 0; }' "nicht dieselben Einheiten"
wert "closure-Parameter mit Einheit an freier Funktion" "x86" "$FH"'
fn p(f: closure(Km): M, k: M): M { return f(k); }
fn main(): int64 { var k: M := 2000; PrintLn(p(fn(x: Km): M { return x; }, k)); return 0; }' "2000.000000"
laut "closure-Aufruf ueber Dimensionsgrenzen" "$FH"'
fn main(): int64 { var cl: closure(Km): M := fn(x: Km): M { return x; }; var s: S := 1; var m: M := cl(s); return 0; }' "Dimensionsgrenzen"
# #4038: `var f := d` kennt die Signatur; f(2) liefert wie d(2) einen f64 (vorher die Bits als Ganzzahl).
wert "ein Faktor: Funktionswert bleibt frei" "x86" 'dim L;
utype M: L = 1;
fn d(x: M): M { return x; }
fn main(): int64 { var f := d; PrintLn(f(2)); var g: fn(M): M := null; if (g != null) { return 1; } var l := fn(x: M): M { return x; }; return 0; }' "2.000000"

wert "f64-Argumente ueber Feld und Array-Element" "x86" 'type F = fn(f64): f64;
type St = struct { f: fn(f64): f64; g: F; };
type K = class { f: F; t: [2]F; };
fn d(x: f64): f64 { return x + 0.5; }
var gt: [2]F;
fn main(): int64 {
  var s: St; s.f := d; s.g := d; PrintLn(s.f(3)); PrintLn(s.g(4));
  var a: [1]fn(f64): f64; a[0] := d; PrintLn(a[0](4));
  var b: [2]F; b[1] := d; PrintLn(b[1](5)); gt[0] := d; PrintLn(gt[0](6));
  var k: K := new K(); k.f := d; k.t[1] := d; PrintLn(k.f(7)); PrintLn(k.t[1](8));
  return 0;
}' "3.500000 4.500000 4.500000 5.500000 6.500000 7.500000 8.500000"
wert "f64-Argumente ueber Feld (Struct, Alias, Klasse)" "arm64 riscv64" 'type F = fn(f64): f64;
type St = struct { f: fn(f64): f64; g: F; };
type K = class { f: F; t: [2]F; };
fn d(x: f64): f64 { return x + 0.5; }
var gt: [2]F;
fn main(): int64 { var s: St; s.f := d; s.g := d; PrintLn(s.f(3)); PrintLn(s.g(4)); var k: K := new K(); k.f := d; PrintLn(k.f(7)); return 0; }' "3.500000 4.500000 7.500000"

wert "fn-Typ mit Einheit an Feld, Element, Rueckgabe, Methodenparameter" "x86 arm64 riscv64" 'dim L; dim T;
utype M: L = 1;
utype Km: L = 1000;
type F = fn(Km): M;
type St = struct { f: F; g: fn(M): Km; };
type K = class {
  h: F;
  t: [2]F;
  fn Set(x: F) { self.h := x; }
  fn Get(): F { return self.h; }
  fn Ruf(x: F, k: M): M { return x(k); }
  static fn S(x: F, k: M): M { return x(k); }
};
fn d(x: Km): M { return x; }
fn e(x: M): Km { return x; }
fn r(): F { return d; }
fn r2(): fn(M): Km { return e; }
fn ufcs(k: int64, x: F, w: M): M { return x(w); }
fn main(): int64 {
  var k: M := 3000;
  var s: St; s.f := d; s.g := e; PrintLn(s.f(k)); var kk: Km := s.g(k); PrintLn(kk);
  var s2: St := St { f: d, g: e }; PrintLn(s2.f(k));
  var a: [2]F; a[0] := d; PrintLn(a[0](k));
  var a2: [2]F := [d, d]; PrintLn(a2[1](k));
  var b: [2]F := a2; PrintLn(b[0](k));
  var h: F := r(); PrintLn(h(k)); var h2 : fn(M): Km := r2(); var k2: Km := h2(k); PrintLn(k2);
  var o: K := new K(); o.Set(d); PrintLn(o.h(k)); var g: F := o.Get(); PrintLn(g(k));
  PrintLn(o.Ruf(d, k)); PrintLn(o.Ruf(fn(x: Km): M { return x; }, k)); PrintLn(K.S(s.f, k));
  o.t[1] := s.f; PrintLn(o.t[1](k));
  var z: int64 := 0; PrintLn(ufcs(z, d, k));
  var sum: M := s.f(k) + a[0](k); PrintLn(sum);
  return 0;
}' "3000.000000 3.000000 3000.000000 3000.000000 3000.000000 3000.000000 3000.000000 3.000000 3000.000000 3000.000000 3000.000000 3000.000000 3000.000000 3000.000000 3000.000000 6000.000000"
FK='dim L; dim T;
utype M: L = 1;
utype Km: L = 1000;
type F = fn(Km): M;
utype S: T = 1;
type St = struct { f: F; };
type K = class { h: F; t: [2]F; fn Ruf(x: F, k: M): M { return x(k); } };
type P = class { n: int64; fn Nimm(a: int64) { PrintLn(a); } };
fn d(x: Km): M { return x; }
fn m(x: M): M { return x; }
fn plain(x: f64): f64 { return x; }
fn pf(x: fn(f64): f64): int64 { return 0; }'
lautIr "fn-Typ-Stelle 1" "$FK"'
fn main(): int64 { var s: St; s.f := plain; return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ-Stelle 3" "$FK"'
fn main(): int64 { var s: St := St { f: m }; return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ-Stelle 5" "$FK"'
fn main(): int64 { var a: [2]F := [d, m]; return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ-Stelle 6" "$FK"'
fn main(): int64 { var a: [2]F; var b: [2]fn(M): M := a; return 0; }' "Arrays von fn-Typen"
lautIr "fn-Typ-Stelle 8" "$FK"'
fn main(): int64 { var a: F[]; return 0; }' "an dieser Stelle"
lautIr "fn-Typ-Stelle 9" "$FK"'
fn main(): int64 { var a: [2]F; var x: int64 := a[0]; return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ-Stelle 11" "$FK"'
fn q(): F { return m; }
fn main(): int64 { return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ-Stelle 13" "$FK"'
fn q(): int64 { var s: St; return s.f; }
fn main(): int64 { return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ-Stelle 15" "$FK"'
fn main(): int64 { var k: K := new K(); var q: M := k.Ruf(m, 1); return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ-Stelle 16" "$FK"'
fn main(): int64 { var s: St; return pf(s.f); }' "nicht dieselben Einheiten"
lautIr "fn-Typ-Stelle 17" "$FK"'
fn main(): int64 { var s: St; var p: P := new P(); p.Nimm(s.f); return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ-Stelle 18" "$FK"'
fn main(): int64 { var s: St; var x: int64 := 0; x := s.f; return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ-Stelle 19" "$FK"'
fn main(): int64 { var s: St; s.f := d; var sk: S := 1; var q: M := s.f(sk); return 0; }' "Dimensionsgrenzen"
lautIr "fn-Typ-Stelle 20" "$FK"'
fn main(): int64 { var a: [2]F; a[0] := d; var sk: S := 1; var q: M := a[0](sk); return 0; }' "Dimensionsgrenzen"
lautIr "fn-Typ-Stelle 21" "$FK"'
fn main(): int64 { var s: St; s.f := d; var sk: S := s.f(1); return 0; }' "Dimensionsgrenzen"
lautIr "fn-Typ-Stelle 22" "$FK"'
fn main(): int64 { var k: K := new K(); var g := k.Ruf; return 0; }' "Methodenwert"
lautIr "fn-Typ-Stelle 25" "$FK"'
type A = class { virtual fn V(x: F) {} };
type B = class extends A { override fn V(x: fn(M): M) {} };
fn main(): int64 { return 0; }' "verschiedenen Einheiten"
lautIr "fn-Typ-Stelle 26" "$FK"'
type C = class { fn Create(x: F) {} };
fn main(): int64 { var c: C := new C(m); return 0; }' "nicht dieselben Einheiten"
lautIr "fn-Typ-Stelle 29" "$FK"'
fn main(): int64 { var s: St; s.f := d; var f: fn(M): M := s.f; return 0; }' "nicht dieselben Einheiten"

laut "fn-Parameter mit Einheit ueber ein Interface" 'dim L;
utype M: L = 1;
utype Km: L = 1000;
type F = fn(Km): M;
type I = interface { fn Ruf(x: F); };
fn plain(x: f64): f64 { return x; }
type C = class implements I { fn Ruf(x: F) {} };
fn main(): int64 { var i: I := new C(); i.Ruf(plain); return 0; }' "nicht dieselben Einheiten"

cat > "$TMP/u/fa.lyx" <<'EOT'
unit u.fa;
pub type F = fn(f64): f64;
pub type St = struct { f: fn(f64): f64; };
fn d(x: f64): f64 { return x + 0.5; }
var g: F;
fn q(f: F): f64 { return f(7); }
pub fn p1(): f64 { return q(d); }
pub fn p2(): f64 { g := d; return g(3); }
pub fn p3(): f64 { var s: St; s.f := d; return s.f(4); }
EOT
wert "f64 ueber fn-Alias, Modulvariable und Feld im Rumpf einer Unit" "x86 arm64 riscv64" 'import u.fa;
fn main(): int64 { PrintLn(p1()); PrintLn(p2()); PrintLn(p3()); return 0; }' "7.500000 3.500000 4.500000"

FW='dim L;
utype M: L = 1;
utype Km: L = 1000;
type F = fn(Km): M;
fn d(x: Km): M { return x; }
'
laut "Funktionswert ungeprueft b1" "$FW"'
fn main(): int64 { var k: M := 3000; var a: [2]F; a[0] := d; var b := a; var m: M := b[0](k); PrintLn(m); return 0; }' "an ein Ziel ohne Typ"
laut "Funktionswert ungeprueft b3" "$FW"'
type C = class { fn Create(x: fn(f64): f64) { PrintLn(x(3000.0)); } };
type St = struct { f: F; };
fn main(): int64 { var s: St; s.f := d; var c: C := new C(s.f); return 0; }' "nicht dieselben Einheiten"
laut "Funktionswert ungeprueft b8" "$FW"'
type St = struct { f: F; };
fn main(): int64 { var s: St; s.f := d; var i: int64 := 1; var g: fn(f64): f64 := match i { case 1 => s.f case _ => s.f }; PrintLn(g(3000.0)); return 0; }' "ohne passenden fn-Typ"
laut "Funktionswert ungeprueft b9" "$FW"'
type St = struct { f: F; };
fn main(): int64 { var s: St; s.f := d; var mp: Map<int64, int64>; mp[1] := s.f; return 0; }' "nicht dieselben Einheiten"
wert "null am fn-Typ mit Einheit" "x86" "$FW"'
type St = struct { f: F; };
fn main(): int64 { var f: F := null; var s: St; s.f := null; if (f != null) { return 1; } f := d; PrintLn(f(3000)); return 0; }' "3000000.000000"
wert "for-in ueber [N]fn mit Einheit" "x86" "$FW"'
fn main(): int64 { var k: M := 3000; var a: [2]F := [d, d]; for g in a { var m: M := g(k); PrintLn(m); } return 0; }' "3000.000000 3000.000000"

[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
