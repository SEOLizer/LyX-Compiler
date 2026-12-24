#!/usr/bin/env bash
# tests/unit_grenze_4018_test.sh — #4018: Ueber die Unit-Grenze auf arm64/riscv64
# (Typen importierter Symbole, geerbter Konstruktor, Enum-Konstanten, `as`/Aufruf
# aus vorkompilierten Units auf Klassen des Einbindenden). Gemessen werden WERTE,
# einmal mit Quell-Import und einmal gegen die .lyu; x86-64 laeuft als Gegenprobe.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

mkdir "$TMP/s"
cat > "$TMP/s/ii.lyx" <<'LYX'
pub type I = interface { fn v(): int64; fn s(a: int64, b: int64): int64; };
pub type A = class { x: int64; virtual fn w(k: int64): int64 { return k + 1; }
    virtual fn neun(a: int64, b: int64, c: int64, d: int64, e: int64, f: int64, g: int64, h: int64): int64 { return 0; } };
pub type B = class extends A { y: int64; };
pub type Ab = class { virtual abstract fn z(): int64; };
LYX
cat > "$TMP/s/uu.lyx" <<'LYX'
import ii;
pub type S = struct { a: int64; b: int64; };
pub type H = struct { s: pchar; };
pub type Fe = struct { v: [3]int32; s: pchar; };
pub type Base = class { x: int64; nm: pchar; fn Create(v: int64) { self.x := v; } };
pub enum E { Rot, Gruen, Blau }
pub var two: [2][2]int64;
pub type V = struct { a: int64; b: int64; };
pub var gv: array<V>;
pub type Q = class { a: int64; b: int64; };
pub type Hv = class { vs: array<V>; };
pub fn setzV() { var v: V; v.a := 51; v.b := 52; push(gv, v); }
pub fn lesV(): int64 { return gv[1].b; }
pub var h: H;
pub var ps: pchar;
pub var m: Map<int64, int64>;
pub var fe: Fe;
pub fn setz() {
    two[0][0] := 1; two[0][1] := 2; two[1][0] := 3; two[1][1] := 4;
    h.s := "abc"; ps := "xyz"; m[1] := 11; fe.v[1] := -5; fe.s := "qrs";
}
pub fn mk(): S { var p: S; p.a := 5; p.b := 6; return p; }
pub fn a8(): [4]int8 { var a: [4]int8; a[1] := -2; return a; }
pub fn dyn(): array<int64> { var a: array<int64>; a.push(31); a.push(32); return a; }
pub fn ruf(i: I): int64 { return i.v() * 1000 + i.s(2, 3); }
pub fn ausZahl(n: int64): int64 { var j: I := n as I; return j.v(); }
pub fn virt(a: A): int64 { return a.w(10); }
pub fn viele(a: A): int64 { return a.neun(1, 2, 3, 4, 5, 6, 7, 8); }
pub fn abst(a: Ab): int64 { return a.z(); }
pub fn istB(a: A): int64 { if a is B { return 1; } return 0; }
pub fn runter(a: A): int64 { var b: B := a as B; return b.w(1); }
type P = class extends A { q: int64; };
pub fn priv(): int64 { var p: P := new P(); return virt(p as A); }
LYX
cat > "$TMP/s/m.lyx" <<'LYX'
import ii;
import uu;
type Kind = class extends Base { fn get(): int64 { return self.x; } };
type C = class extends B implements I {
    fn v(): int64 { return 7; }
    fn s(a: int64, b: int64): int64 { return a * 10 + b; }
    override fn w(k: int64): int64 { return k * 3; }
    override fn neun(a: int64, b: int64, c: int64, d: int64, e: int64, f: int64, g: int64, h: int64): int64 {
        return a * 10000000 + b * 1000000 + c * 100000 + d * 10000 + e * 1000 + f * 100 + g * 10 + h; }
};
type D = class extends A { z: int64; };
type Z = class extends Ab { override fn z(): int64 { return 55; } };
fn main(): int64 {
    setz();
    var x: int64 := two[1][0]; PrintLn(x);
    two[0][1] := 20; x := two[0][1]; PrintLn(x); x := two[1][1]; PrintLn(x);
    x := h.s[1] as int64; PrintLn(x);
    x := ps[1] as int64; PrintLn(x);
    var h2: H; h2.s := "def"; x := h2.s[1] as int64; PrintLn(x);
    x := m[1]; PrintLn(x);
    x := fe.v[1]; PrintLn(x); x := fe.s[2] as int64; PrintLn(x);
    var p := mk(); x := p.b; PrintLn(x); PrintLn(p.a);
    x := a8()[1]; PrintLn(x);
    x := dyn()[1]; PrintLn(x);
    var k: Kind := new Kind(42); PrintLn(k.get());
    var e: E := E.Gruen; PrintLn(e); PrintLn(E.Blau);
    var c: C := new C();
    PrintLn(ruf(c as I));
    var i: I := c as I; PrintLn(ausZahl(i as int64));
    PrintLn(virt(c as A));
    PrintLn(viele(c as A));
    PrintLn(istB(c as A));
    PrintLn(runter(c as A));
    var d: D := new D();
    PrintLn(virt(d as A));
    PrintLn(istB(d as A));
    PrintLn(priv());
    var z: Z := new Z();
    PrintLn(abst(z as Ab));
    // Array<Struct> der Unit: beide Seiten muessen die Elemente inline fuehren.
    setzV(); PrintLn(gv[0].b);
    var w: V; w.a := 61; w.b := 62; push(gv, w); PrintLn(lesV());
    for v in gv { PrintLn(v.a); }
    w.a := 71; gv[0] := w; gv[1].b := 72; PrintLn(gv[0].a); PrintLn(lesV());
    var po: V := pop(gv); PrintLn(po.b); PrintLn(len(gv));
    var hv: Hv := new Hv(); push(hv.vs, w); push(hv.vs, w); hv.vs[1].b := 73;
    PrintLn(hv.vs[1].b); var pf: V := pop(hv.vs); PrintLn(pf.a);
    // `new Q[n]` mit importierter methodenloser Klasse: Belegung = Schrittweite.
    var nq: array<Q> := new Q[1000]; var nw: array<int64> := new int64[1000];
    var iq: int64 := 0; while iq < 1000 { nw[iq] := 7; iq := iq + 1; }
    iq := 0; while iq < 1000 { nq[iq].a := iq; nq[iq].b := 1; iq := iq + 1; }
    var sq: int64 := 0; var sw: int64 := 0; iq := 0;
    while iq < 1000 { sq := sq + nq[iq].a + nq[iq].b; sw := sw + nw[iq]; iq := iq + 1; }
    PrintLn(sq); PrintLn(sw);
    PrintLn(runter(d as A));
    return 0;
}
LYX
SOLL=$'3\n20\n4\n98\n121\n101\n11\n-5\n115\n6\n5\n-2\n32\n42\n1\n2\n7023\n7\n30\n12345678\n1\n3\n11\n0\n11\n55\n52\n62\n51\n61\n71\n72\n72\n1\n73\n71\n500500\n7000\ninvalid cast'

# Nur mit Quell-Import: Enum-Konstante der Unit (in einer .lyu ohne Typ).
cat > "$TMP/s/kk.lyx" <<'LYX'
pub enum F { Null, Eins, Zwei }
pub con K: F := F.Zwei;
LYX
cat > "$TMP/s/kc.lyx" <<'LYX'
import kk;
fn main(): int64 { PrintLn(K); var f: F := K; PrintLn(f); return 0; }
LYX

lauf() { # name verzeichnis datei soll target qemu
    local bin="$TMP/b_$1" aus
    if ! (cd "$2" && "$LYXC" "$3" -I . --std-path="$ROOT" $5 -o "$bin") >"$TMP/c.log" 2>&1; then
        no "$1: uebersetzt nicht"; grep -iE 'error|lyxc:' "$TMP/c.log" | head -5; return; fi
    aus="$(ulimit -v 4000000; timeout 20 $6 "$bin" 2>&1)"
    if [ "$aus" = "$4" ]; then ok "$1"; else no "$1: $(echo "$aus" | tr '\n' ' ')"; fi
}

# x86-64 indiziert kein Aufrufergebnis (#2131, laut): dort ohne die zwei Zeilen.
mkdir "$TMP/x"; cp "$TMP"/s/*.lyx "$TMP/x/"
sed -i '/x := a8()\[1\]/d; /x := dyn()\[1\]/d' "$TMP/x/m.lyx"
lauf x86_64 "$TMP/x" m.lyx $'3\n20\n4\n98\n121\n101\n11\n-5\n115\n6\n5\n42\n1\n2\n7023\n7\n30\n12345678\n1\n3\n11\n0\n11\n55\n52\n62\n51\n61\n71\n72\n72\n1\n73\n71\n500500\n7000\ninvalid cast' "" ""

for z in "arm64:${QEMU_ARM64:-qemu-fehlt}" "riscv64:${QEMU_RISCV64:-qemu-fehlt}"; do
    t="${z%:*}"; q="${z#*:}"
    if ! command -v "$q" >/dev/null; then echo "SKIP $t"; continue; fi
    lauf "$t-quelle" "$TMP/s" m.lyx "$SOLL" "--target=$t" "$q"
    lauf "$t-konstante" "$TMP/s" kc.lyx $'2\n2' "--target=$t" "$q"
    # .lyu in eigenem Verzeichnis OHNE die Unit-Quellen (sonst gewinnt die .lyx).
    mkdir "$TMP/$t"; cp "$TMP"/s/{ii,uu,m}.lyx "$TMP/$t/"
    for u in ii uu; do
        if (cd "$TMP/$t" && "$LYXC" "$u.lyx" --compile-unit "--target=$t" -I . --std-path="$ROOT" -o "$u.lyu") >"$TMP/c.log" 2>&1; then
            rm -f "$TMP/$t/$u.lyx"
        else no "$t-lyu: $u.lyu"; grep -iE 'error|lyxc:' "$TMP/c.log" | head -5; fi
    done
    lauf "$t-lyu" "$TMP/$t" m.lyx "$SOLL" "--target=$t" "$q"
done
# Zwei .lyu verlangen dieselbe Marke; reine Interface-Unit ohne `implements`;
# geerbter f64-Konstruktor mit Ganzzahlliteral.
mkdir "$TMP/z"
cat > "$TMP/z/ij.lyx" <<'LYX'
pub type I = interface { fn v(): int64; };
pub type A = class { x: int64; virtual fn w(k: int64): int64 { return k + 1; } };
pub type B = class extends A { y: int64; };
pub type K = class { g: f64; fn Create(v: f64) { self.g := v; } };
LYX
cat > "$TMP/z/e1.lyx" <<'LYX'
import ij;
pub fn w1(a: A): int64 { return a.w(10); }
pub fn c1(a: A): int64 { var b: B? := a as? B; if b == null { return 0; } return 1; }
pub fn v1(i: I): int64 { return i.v(); }
LYX
sed 's/w1(/w2(/; s/c1(/c2(/; s/v1(/v2(/' "$TMP/z/e1.lyx" > "$TMP/z/e2.lyx"
cat > "$TMP/z/so.lyx" <<'LYX'
pub type J = interface { fn solo(): int64; };
pub type S = class { fn solo(): int64 { return 5; } };
pub fn js(j: J): int64 { return j.solo(); }
pub fn run(): int64 { var s: S := new S(); var j: J := s; return js(j); }
LYX
cat > "$TMP/z/m.lyx" <<'LYX'
import ij;
import e1;
import e2;
import so;
type C = class extends B implements I { fn v(): int64 { return 7; } override fn w(k: int64): int64 { return k * 3; } };
type Y = class extends K { fn get(): f64 { return self.g; } };
fn main(): int64 {
    var c: C := new C();
    PrintLn(w1(c as A)); PrintLn(w2(c as A));
    PrintLn(c1(c as A)); PrintLn(c2(c as A));
    PrintLn(v1(c as I)); PrintLn(v2(c as I));
    PrintLn(run());
    var k: Y := new Y(3); PrintLn(k.get());
    return 0;
}
LYX
for z in "arm64:${QEMU_ARM64:-qemu-fehlt}" "riscv64:${QEMU_RISCV64:-qemu-fehlt}"; do
    t="${z%:*}"; q="${z#*:}"
    if ! command -v "$q" >/dev/null; then echo "SKIP $t"; continue; fi
    mkdir "$TMP/z-$t"; cp "$TMP"/z/*.lyx "$TMP/z-$t/"
    for u in ij e1 e2 so; do
        (cd "$TMP/z-$t" && "$LYXC" "$u.lyx" --compile-unit "--target=$t" -I . --std-path="$ROOT" -o "$u.lyu") >"$TMP/c.log" 2>&1 || { no "$t-zwei: $u.lyu"; grep -iE 'error|lyxc:' "$TMP/c.log" | head -5; }
    done
    for u in ij e1 e2 so; do rm -f "$TMP/z-$t/$u.lyx"; done
    lauf "$t-zwei-lyu" "$TMP/z-$t" m.lyx $'30\n30\n1\n1\n7\n7\n5\n3.000000' "--target=$t" "$q"
done
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
