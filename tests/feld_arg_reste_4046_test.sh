#!/usr/bin/env bash
# tests/feld_arg_reste_4046_test.sh -- #4046: festes Array-Feld als Argument an
# super.M, Interfaces, generische Funktionen und als `x[i].a`; Zeigerzugriff neben dem
# Rueckschreiben wird abgewiesen (er saehe die Kopie nicht). Werte gemessen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
H='type H = struct { n: int64; a: int64[4]; };'

pruef() {
  local z t run got
  for z in linux arm64 riscv64; do
    [ "$z" = arm64 ] && [ -z "$QEMU_ARM64" ] && { echo "HINWEIS: kein qemu-aarch64"; continue; }
    [ "$z" = riscv64 ] && [ -z "$QEMU_RISCV64" ] && { echo "HINWEIS: kein qemu-riscv64"; continue; }
    t=""; [ "$z" = linux ] || t="--target=$z"
    rm -f "$TMP/p.bin"
    "$LYXC" "$TMP/$1.lyx" --std-path="$ROOT" $t -o "$TMP/p.bin" >"$TMP/c.log" 2>&1
    [ -f "$TMP/p.bin" ] || { echo "FAIL $1 ($z) uebersetzt nicht: $(grep -m2 -i 'error' "$TMP/c.log")"; FAIL=1; continue; }
    run=""; [ "$z" = arm64 ] && run="$QEMU_ARM64"; [ "$z" = riscv64 ] && run="$QEMU_RISCV64"
    got="$(timeout 60 $run "$TMP/p.bin" 2>&1)"
    if [ "$got" = "$2" ]; then echo "PASS $1 ($z)"; else echo "FAIL $1 ($z): '$got' statt '$2'"; FAIL=1; fi
  done
}
nein() {
  if "$LYXC" "$TMP/$1.lyx" --std-path="$ROOT" -o "$TMP/n.bin" >"$TMP/c.log" 2>&1; then echo "FAIL $1 angenommen"; FAIL=1
  elif grep -q "$2" "$TMP/c.log"; then echo "PASS $1 abgewiesen"
  else echo "FAIL $1: $(grep -m1 error "$TMP/c.log")"; FAIL=1; fi
}

printf '%s\nfn g<T>(x: int64[4], t: T): int64 { x[0] := x[0] + 1; return x[0] + len(x); }\nfn main(): int64 { var h: H; h.a[0] := 1; PrintInt(g<int64>(h.a, 2)); PrintInt(h.a[0]); return 0; }\n' "$H" > "$TMP/gen.lyx"
pruef gen 62
printf '%s\ntype B = class { virtual fn s(x: int64[4]): int64 { x[1] := x[1] + 2; return x[0]; } };\ntype C = class extends B { override fn s(x: int64[4]): int64 { var h: H; h.a[0] := 4; var r: int64 := super.s(h.a); return r*100 + h.a[1]*10 + x[0]; } };\nfn main(): int64 { var c: C := new C(); var a: int64[4]; a[0] := 7; PrintInt(c.s(a)); return 0; }\n' "$H" > "$TMP/sup.lyx"
pruef sup 427
printf '%s\nfn f(x: int64[4]): int64 { x[0] := x[0] + 1; return x[0]; }\nfn main(): int64 { var arr: [3]H; arr[1].a[0] := 5; var i: int64 := 1; PrintInt(f(arr[i].a)); PrintInt(f(arr[1].a)); PrintInt(arr[1].a[0]);\n  var d: array<H>; var h: H; push(d, h); push(d, h); PrintInt(f(d[1].a)); PrintInt(d[1].a[0]); PrintInt(d[0].a[0]); return 0; }\n' "$H" > "$TMP/elem.lyx"
pruef elem 677110
# Zeigerzugriff, der das Feld nicht trifft, ohne Feldschreiben: bleibt erlaubt.
printf '%s\nfn f(x: int64[4], p: ^int64): int64 { p^ := 9; return x[0]; }\nfn main(): int64 { var h: H; var v: int64 := 0; var p: ^int64 := @v; PrintInt(f(h.a, p) + v); return 0; }\n' "$H" > "$TMP/lesen.lyx"
pruef lesen 9

printf '%s\ntype B = class { virtual fn s(x: int64[4]): int64 { return x[0]; } };\ntype C = class extends B { a: int64[4]; override fn s(x: int64[4]): int64 { return super.s(self.a); } };\nfn main(): int64 { var c: C := new C(); var a: int64[4]; return c.s(a); }\n' "$H" > "$TMP/selbst.lyx"
nein selbst 'dasselbe Objekt'
printf '%s\nfn f(x: int64[4], p: ^int64): int64 { x[1] := 3; p^ := 9; return 0; }\nfn main(): int64 { var h: H; var p: ^int64 := ((@h) as int64 + 8) as ^int64; return f(h.a, p); }\n' "$H" > "$TMP/ali.lyx"
nein ali 'ueber einen Zeiger'
printf '%s\nfn f(x: int64[4], p: ^int64): int64 { x[0] := 3; return p^; }\nfn main(): int64 { var h: H; var p: ^int64 := ((@h) as int64 + 8) as ^int64; return f(h.a, p); }\n' "$H" > "$TMP/alir.lyx"
nein alir 'ueber einen Zeiger'
printf '%s\nfn f(x: int64[4]): int64 { return x[0]; }\nfn main(): int64 { var arr: [3]H; return f(arr[len(arr) - 1].a); }\n' "$H" > "$TMP/ix.lyx"
nein ix 'Zahl oder ein Local'

# virtuell: jede Ueberschreibung wird geprueft, Rueckschreiben wenn EINE schreibt
printf '%s\ntype B = class { virtual fn s(x: int64[4]): int64 { return x[0]; } };\ntype C = class extends B { override fn s(x: int64[4]): int64 { return x[0] + 1; } };\ntype D = class extends C { override fn s(x: int64[4]): int64 { x[1] := 5; return x[0] + 2; } };\nfn main(): int64 { var h: H; h.a[0] := 1; var b: B := new D(); PrintInt(b.s(h.a)); PrintInt(h.a[1]); b := new C(); PrintInt(b.s(h.a)); PrintInt(h.a[1]); b := new B(); PrintInt(b.s(h.a)); return 0; }\n' "$H" > "$TMP/virt.lyx"
pruef virt 35251
printf '%s\ntype B = class { abstract fn s(x: int64[4]): int64; };\ntype C = class extends B { override fn s(x: int64[4]): int64 { x[0] := 8; return 0; } };\nfn main(): int64 { var h: H; var b: B := new C(); b.s(h.a); PrintInt(h.a[0]); return 0; }\n' "$H" > "$TMP/virta.lyx"
pruef virta 8
printf '%s\ntype B = class { virtual fn s(x: int64[4]): int64 { return x[0]; } };\nvar keep: int64[4];\ntype C = class extends B { override fn s(x: int64[4]): int64 { keep := x; return 0; } };\nfn main(): int64 { var h: H; var b: B := new C(); return b.s(h.a); }\n' "$H" > "$TMP/virtn.lyx"
nein virtn 'nicht nur als'
# Interface: jeder Rumpf des Namens in der Datei (schreibend, lesend, geerbt, Default).
printf '%s\ntype I = interface { fn s(x: int64[4]): int64; fn d(x: int64[4]): int64 { x[2] := 6; return x[0]; } };\ntype B = class { fn s(x: int64[4]): int64 { x[1] := 5; return x[0] + 1; } };\ntype C = class extends B implements I { fn z(): int64 { return 0; } };\ntype D = class implements I { fn s(x: int64[4]): int64 { return x[0] + 2; } };\nfn main(): int64 { var h: H; h.a[0] := 1; var i: I := new C(); PrintInt(i.s(h.a)); PrintInt(h.a[1]); h.a[1] := 0; i := new D(); PrintInt(i.s(h.a)); PrintInt(h.a[1]); PrintInt(i.d(h.a)); PrintInt(h.a[2]); return 0; }\n' "$H" > "$TMP/if.lyx"
pruef if 253016
printf 'type H = struct { n: int64; a: f64[4]; };\ntype I = interface { fn s(x: f64[4]): int64; };\ntype C = class implements I { fn s(x: f64[4]): int64 { x[0] := x[0] * 2.0; return len(x); } };\nfn main(): int64 { var h: H; h.a[0] := 3.5; var i: I := new C(); PrintInt(i.s(h.a)); PrintInt(h.a[0] as int64); return 0; }\n' > "$TMP/iff.lyx"
pruef iff 47
printf '%s\nvar keep: int64[4];\ntype I = interface { fn s(x: int64[4]): int64; };\ntype C = class implements I { fn s(x: int64[4]): int64 { keep := x; return 0; } };\nfn main(): int64 { var h: H; var i: I := new C(); return i.s(h.a); }\n' "$H" > "$TMP/ifn.lyx"
nein ifn 'nicht nur als'
# eine Fassung schreibt p[i], eine andere dasselbe Feld direkt: das Rueckschreiben loeschte es
for art in iface virt; do
  if [ $art = iface ]; then K='type I = interface { fn s(x: int64[4]): int64; };\ntype B = class implements I { a: int64[4]; fn s(x: int64[4]): int64 { x[0] := 1; return 0; } };\ntype C = class extends B { fn z(): int64 { return 0; } };\ntype D = class implements I { a: int64[4]; fn s(x: int64[4]): int64 { self.a[0] := 9; return 0; } };'; T=I; N=D
  else K='type B = class { a: int64[4]; virtual fn s(x: int64[4]): int64 { x[0] := 1; return 0; } };\ntype D = class extends B { override fn s(x: int64[4]): int64 { self.a[0] := 9; return 0; } };'; T=B; N=D; fi
  printf "$K\nfn main(): int64 { var d: $N := new $N(); var i: $T := d; return i.s(d.a); }\n" > "$TMP/zw_$art.lyx"
  nein zw_$art 'auf anderem Weg'
done
# Eine importierte Klasse kann das Interface erfuellen: ihr Rumpf wird mitgeprueft, ihr
# Schreiben kommt zurueck (#4046, vorher abgewiesen).
printf 'unit iu;\npub type K = class { fn s(x: int64[4]): int64 { x[0] := 99; return 1; } };\n' > "$TMP/iu.lyx"
printf 'import iu;\n%s\ntype I = interface { fn s(x: int64[4]): int64; };\ntype L = class implements I { fn s(x: int64[4]): int64 { return x[0]; } };\ntype C = class extends K implements I { fn z(): int64 { return 0; } };\nfn main(): int64 { var h: H; var i: I := new C(); PrintInt(i.s(h.a)); PrintInt(h.a[0]); return 0; }\n' "$H" > "$TMP/im_erbt.lyx"
( cd "$TMP" && pruef im_erbt 199; exit $FAIL ) || FAIL=1
# Empfaenger vom IMPORTIERTEN Interface-Typ (Rumpf privat oder transitiv): vorher rc 139,
# dann abgewiesen, jetzt Kopie mit Rueckschreiben. Variable und Aufrufergebnis.
printf 'unit pv;\ntype P = class implements Q { fn s(x: int64[4]): int64 { x[0] := 99; return 1; } };\npub type Q = interface { fn s(x: int64[4]): int64; };\npub fn mk(): Q { return new P(); }\n' > "$TMP/pv.lyx"
printf 'unit tv;\nimport iu;\npub type Q = interface { fn s(x: int64[4]): int64; };\npub fn mk(): Q { return new K(); }\n' > "$TMP/tv.lyx"
for u in pv tv; do
  printf 'import %s;\n%s\nfn main(): int64 { var h: H; var q: Q := mk(); PrintInt(q.s(h.a)); PrintInt(h.a[0]); h.a[0] := 0; PrintInt(mk().s(h.a)); PrintInt(h.a[0]); return 0; }\n' $u "$H" > "$TMP/${u}_q.lyx"
  ( cd "$TMP" && pruef ${u}_q 199199; exit $FAIL ) || FAIL=1
done
# lokaler und importierter Rumpf an derselben Aufrufstelle
printf 'import pv;\n%s\ntype L = class implements Q { fn s(x: int64[4]): int64 { x[1] := 7; return 2; } };\nfn ruf(q: Q): int64 { var h: H; PrintInt(q.s(h.a)); PrintInt(h.a[0]); PrintInt(h.a[1]); return 0; }\nfn main(): int64 { ruf(new L()); return ruf(mk()); }\n' "$H" > "$TMP/beide.lyx"
( cd "$TMP" && pruef beide 2071990; exit $FAIL ) || FAIL=1
# Methode einer importierten Klasse (gleicher Weg)
printf 'import iu;\n%s\nfn main(): int64 { var h: H; var k: K := new K(); PrintInt(k.s(h.a)); PrintInt(h.a[0]); return 0; }\n' "$H" > "$TMP/kl.lyx"
( cd "$TMP" && pruef kl 199; exit $FAIL ) || FAIL=1
# Ein importierter Rumpf behaelt das Array: abgewiesen
printf 'unit bh;\nvar g: int64[4];\ntype P = class implements Q { fn s(x: int64[4]): int64 { g := x; return 1; } };\npub type Q = interface { fn s(x: int64[4]): int64; };\npub fn mk(): Q { return new P(); }\n' > "$TMP/bh.lyx"
printf 'import bh;\n%s\nfn main(): int64 { var h: H; return mk().s(h.a); }\n' "$H" > "$TMP/bhn.lyx"
( cd "$TMP" && nein bhn 'nicht jeder Methodenrumpf'; exit $FAIL ) || FAIL=1
# Rumpf in einem `@if`-Block der Unit: fehlte er im Urteil, ginge sein Schreiben verloren
printf 'unit ai;\ntype A = class implements Q { fn s(x: int64[4]): int64 { return x[0]; } };\n@if (TARGET_OS == OS_LINUX) {\n  type B = class implements Q { fn s(x: int64[4]): int64 { x[0] := 99; return 1; } };\n}\npub type Q = interface { fn s(x: int64[4]): int64; };\npub fn mk(): Q { return new B(); }\n' > "$TMP/ai.lyx"
printf 'import ai;\n%s\nfn main(): int64 { var h: H; PrintInt(mk().s(h.a)); PrintInt(h.a[0]); return 0; }\n' "$H" > "$TMP/aim.lyx"
if ( cd "$TMP" && "$LYXC" aim.lyx --std-path="$ROOT" -o aim.bin >c.log 2>&1 ); then
  [ "$("$TMP/aim.bin")" = 199 ] && echo "PASS Rumpf im @if-Block" || { echo "FAIL Rumpf im @if-Block: $("$TMP/aim.bin")"; FAIL=1; }
else echo "PASS Rumpf im @if-Block abgewiesen"; fi
# Unit nur als .lyu: ihre privaten Ruempfe sind unsichtbar
mkdir "$TMP/nl" "$TMP/nl/u"
cp "$TMP/pv.lyx" "$TMP/nl/pv.lyx"
( cd "$TMP/nl" && "$LYXC" --std-path="$ROOT" --compile-unit pv.lyx -o u/pv.lyu >c.log 2>&1 && mv pv.lyx pv.quelle ) || { echo "FAIL pv.lyu"; FAIL=1; }
printf 'import pv;\n%s\nfn main(): int64 { var h: H; var q: Q := mk(); return q.s(h.a); }\n' "$H" > "$TMP/nl/m.lyx"
if ( cd "$TMP/nl" && "$LYXC" m.lyx --std-path="$ROOT" -I u -o m.bin >c.log 2>&1 ); then echo "FAIL .lyu angenommen"; FAIL=1
elif grep -q 'nur als .lyu' "$TMP/nl/c.log"; then echo "PASS .lyu abgewiesen"
else echo "FAIL .lyu: $(grep -m1 error "$TMP/nl/c.log")"; FAIL=1; fi
# eine Fassung schreibt p[i], eine andere das Feld direkt: das Rueckschreiben loeschte es
printf 'unit zz;\ntype A = class implements Q { fn s(x: int64[4]): int64 { x[0] := 1; return 0; } };\ntype B = class implements Q { a: int64[4]; fn s(x: int64[4]): int64 { self.a[1] := 9; return 0; } };\npub type Q = interface { fn s(x: int64[4]): int64; };\npub fn mk(): Q { return new A(); }\n' > "$TMP/zz.lyx"
printf 'import zz;\n%s\nfn main(): int64 { var h: H; return mk().s(h.a); }\n' "$H" > "$TMP/zzn.lyx"
( cd "$TMP" && nein zzn 'auf anderem Weg'; exit $FAIL ) || FAIL=1
# Empfaenger ist das Objekt selbst
printf 'import pv;\ntype L = class implements Q { a: int64[4]; fn s(x: int64[4]): int64 { return x[0]; } };\nfn main(): int64 { var l: L := new L(); var q: Q := l; return q.s(l.a) + l.s(l.a); }\n' > "$TMP/se.lyx"
( cd "$TMP" && nein se 'weiteren Argumenten'; exit $FAIL ) || FAIL=1
# ^int64 auf ein Skalarfeld ueber ein Interface (keine Kopie noetig): lesen und schreiben.
printf 'type H = struct { n: int64; m: int64; };\ntype I = interface { fn r(p: ^int64): int64; fn w(p: ^int64): int64; };\ntype C = class implements I { fn r(p: ^int64): int64 { return p^; } fn w(p: ^int64): int64 { p^ := 8; return 0; } };\nfn main(): int64 { var h: H; h.n := 3; h.m := 4; var i: I := new C(); PrintInt(i.r(@h.n)); i.w(@h.m); PrintInt(h.m); return 0; }\n' > "$TMP/zg.lyx"
pruef zg 38
# `f()^^` aus einer anderen Unit: lesen, schreiben, f64, Struct-Ziel
cat > "$TMP/pu.lyx" <<'LYX'
unit pu;
pub type S = struct { a: int64; };
var v: int64 := 41;
var p: ^int64 := null;
var f: f64 := 2.5;
var pf: ^f64 := null;
var s: S;
var ps: ^S := null;
pub fn zz(): ^^int64 { p := @v; return @p; }
pub fn zf(): ^^f64 { pf := @f; return @pf; }
pub fn zs(): ^^S { ps := @s; s.a := 6; return @ps; }
pub fn wert(): int64 { return v; }
LYX
printf 'import pu;\nfn main(): int64 { PrintInt(zz()^^); zz()^^ := 7; PrintInt(wert()); PrintInt((zf()^^ * 2.0) as int64); PrintInt(zs()^^.a); PrintInt(zz()^^ + 1); return 0; }\n' > "$TMP/pm.lyx"
( cd "$TMP" && pruef pm 417568; exit $FAIL ) || FAIL=1

exit $FAIL
