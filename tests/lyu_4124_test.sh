#!/usr/bin/env bash
# tests/lyu_4124_test.sh -- #4124. Teil 1: ein privater Typ der Unit, der so heisst
# wie ein Typ des Programms. Stand er in einer Signatur oder einem Feld, las der
# Einbindende den EIGENEN Typ: Segfault (x86) bzw. 0 (arm64/riscv64).
# Gemessen wird die Ausgabe, aus der Quelle und aus der .lyu ohne Quelle.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
no() { echo "FAIL $1"; FAIL=1; }
bau() { (ulimit -v 4000000; timeout 120 "$LYXC" --std-path="$ROOT" "$@") >"$TMP/log" 2>&1; }
# <name> <Ausgabe> [Ziele]; Quellen in $TMP/<name>/{m.lyx,*.lyx}
fall() {
  local d="$TMP/$1" z w u out r cf mf
  for z in ${3:-x86_64 arm64 riscv64}; do
    case $z in x86_64) r=""; mf=""; cf="--with-objcode" ;;
      arm64) r="$QEMU_ARM64"; mf="--target=$z"; cf="$mf" ;;
      riscv64) r="$QEMU_RISCV64"; mf="--target=$z"; cf="$mf" ;; esac
    [ $z = x86_64 ] || [ -n "$r" ] || { echo "SKIP $1 $z"; continue; }
    for w in quelle lyu; do
      rm -rf "$d/b"; mkdir -p "$d/b"
      cp "$d/m.lyx" "$d/b/"
      for u in "$d"/[abk].lyx "$d"/j.lyx; do   # j importiert k
        [ -f "$u" ] || continue
        if [ $w = quelle ]; then cp "$u" "$d/b/"
        else bau $cf -I "$d/b" --compile-unit "$u" -o "$d/b/$(basename "$u" .lyx).lyu" || no "$1 $z: compile-unit $(grep -i error "$TMP/log" | head -2)"; fi
      done
      if ! (cd "$d/b" && bau $mf -I. m.lyx -o m); then no "$1 $z $w: $(grep -i error "$TMP/log" | head -2)"; continue; fi
      out=$(ulimit -c 0; timeout 30 $r "$d/b/m" 2>&1)
      [ "$out" = "$2" ] && echo "PASS $1 $z $w" || no "$1 $z $w: '$out' statt '$2'"
    done
  done
}

# #4124: private Struct mit Methode als Rueckgabe
mkdir -p "$TMP/methode_pub_rueckgabe"
cat > "$TMP/methode_pub_rueckgabe/k.lyx" <<'EOF'
unit k;
type P = struct { a: int64; b: int64; c: int64; d: int64; e: int64; f: int64; g: int64; h: int64; fn h1(): int64 { return self.h; } };
pub fn mk(): P { var p: P; p.h := 6; return p; }
EOF
cat > "$TMP/methode_pub_rueckgabe/m.lyx" <<'EOF'
import k;
type P = struct { y: int64; fn h1(): int64 { return self.y; } };
fn main(): int64 { var p: P; p.y := 3; var q := mk(); PrintInt(q.h1()); PrintInt(p.h1()); return 0; }
EOF
fall methode_pub_rueckgabe 63

# Rueckgabe, gleiche Feldnamen in anderer Lage
mkdir -p "$TMP/felder_vertauscht"
cat > "$TMP/felder_vertauscht/k.lyx" <<'EOF'
unit k;
type P = struct { s: pchar; n: int64; };
pub fn mk(): P { var p: P; p.s := "a"; p.n := 5; return p; }
EOF
cat > "$TMP/felder_vertauscht/m.lyx" <<'EOF'
import k;
type P = struct { n: int64; s: pchar; };
fn main(): int64 { var p: P; p.n := 9; var q := mk(); PrintInt(q.n); PrintStr(q.s); PrintInt(p.n); return 0; }
EOF
fall felder_vertauscht 5a9

# in Methodensignaturen einer pub-Klasse
mkdir -p "$TMP/methodensignatur"
cat > "$TMP/methodensignatur/k.lyx" <<'EOF'
unit k;
type P = struct { a: int64; b: int64; c: int64; d: int64; e: int64; f: int64; g: int64; h: int64; fn z(): int64 { return 1; } };
pub type C = class { x: int64; fn mk(): P { var p: P; p.h := 6; return p; } fn use(p: P): int64 { return p.h; } };
EOF
cat > "$TMP/methodensignatur/m.lyx" <<'EOF'
import k;
type P = struct { y: int64; fn z(): int64 { return 2; } };
fn main(): int64 { var c: C := new C(); PrintInt(c.use(c.mk())); var p: P; PrintInt(p.z()); return 0; }
EOF
fall methodensignatur 62

# pub var vom privaten Typ
mkdir -p "$TMP/globale"
cat > "$TMP/globale/k.lyx" <<'EOF'
unit k;
type P = struct { a: int64; b: int64; c: int64; d: int64; e: int64; f: int64; g: int64; h: int64; };
pub var G: P;
pub fn set() { G.h := 7; }
pub fn get(): int64 { return G.h; }
EOF
cat > "$TMP/globale/m.lyx" <<'EOF'
import k;
type P = struct { y: int64; };
fn main(): int64 { var p: P; p.y := 3; set(); PrintInt(get()); PrintInt(p.y); return 0; }
EOF
fall globale 73

# private Klasse in Signaturen
mkdir -p "$TMP/klasse_privat"
cat > "$TMP/klasse_privat/k.lyx" <<'EOF'
unit k;
type P = class { a: int64; b: int64; c: int64; d: int64; e: int64; f: int64; g: int64; h: int64; fn h1(): int64 { return self.h; } };
pub fn mk(): P { var p: P := new P(); p.h := 6; return p; }
pub fn use(p: P): int64 { return p.h; }
EOF
cat > "$TMP/klasse_privat/m.lyx" <<'EOF'
import k;
type P = class { y: int64; fn h1(): int64 { return self.y; } };
fn main(): int64 { var p: P := new P(); p.y := 3; PrintInt(use(mk())); PrintInt(p.h1()); return 0; }
EOF
fall klasse_privat 63

# zwei Units mit gleichnamigem privatem Struct
mkdir -p "$TMP/zwei_units"
cat > "$TMP/zwei_units/j.lyx" <<'EOF'
unit j;
type P = struct { q: int64; fn z(): int64 { return self.q; } };
pub fn mj(): P { var p: P; p.q := 8; return p; }
pub fn jj(): int64 { return mj().z(); }
EOF
cat > "$TMP/zwei_units/k.lyx" <<'EOF'
unit k;
type P = struct { a: int64; b: int64; c: int64; d: int64; e: int64; f: int64; g: int64; h: int64; fn z(): int64 { return self.h; } };
pub fn mk(): P { var p: P; p.h := 6; return p; }
pub fn kk(): int64 { return mk().z(); }
EOF
cat > "$TMP/zwei_units/m.lyx" <<'EOF'
import k; import j;
fn main(): int64 { PrintInt(kk()); PrintInt(jj()); var a := mk(); var b := mj(); PrintInt(a.z()); PrintInt(b.z()); return 0; }
EOF
fall zwei_units 6868

# Teil 2: `dispose` in der Unit muss die Groesse der Ableitung nehmen, die nur
# das Programm (oder eine zweite Unit) kennt. Gemessen: der Block wird wiederverwendet.
mkdir -p "$TMP/dispose_programm"
cat > "$TMP/dispose_programm/k.lyx" <<'EOF'
unit k;
pub type B = class { a: int64; };
pub fn frei(x: B) { dispose x; }
EOF
cat > "$TMP/dispose_programm/m.lyx" <<'EOF'
import k;
type D = class extends B { c: int64; d: int64; e: int64; f: int64; g: int64; h: int64; i: int64; j: int64; };
fn main(): int64 { var i: int64 := 0; var first: int64 := 0; var last: int64 := 0;
  while (i < 100) { var d: D := new D(); d.f := i; last := d as int64; if (i == 0) { first := last; } frei(d as B); i := i + 1; }
  PrintInt(last - first); return 0; }
EOF
fall dispose_programm 0

mkdir -p "$TMP/dispose_programm_virtuell"
cat > "$TMP/dispose_programm_virtuell/k.lyx" <<'EOF'
unit k;
pub type B = class { a: int64; fn g(): int64 { return 1; } };
pub fn frei(x: B) { dispose x; }
EOF
cat > "$TMP/dispose_programm_virtuell/m.lyx" <<'EOF'
import k;
type D = class extends B { c: int64; d: int64; e: int64; f: int64; g: int64; h: int64; i: int64; j: int64; };
fn main(): int64 { var i: int64 := 0; var first: int64 := 0; var last: int64 := 0;
  while (i < 100) { var d: D := new D(); d.f := i; last := d as int64; if (i == 0) { first := last; } frei(d as B); i := i + 1; }
  PrintInt(last - first); return 0; }
EOF
fall dispose_programm_virtuell 0

mkdir -p "$TMP/dispose_zwei_units"
cat > "$TMP/dispose_zwei_units/j.lyx" <<'EOF'
unit j;
import k;
pub type E = class extends B { q: int64; w: int64; };
pub fn mkE(): E { return new E(); }
EOF
cat > "$TMP/dispose_zwei_units/k.lyx" <<'EOF'
unit k;
pub type B = class { a: int64; };
pub fn frei(x: B) { dispose x; }
EOF
cat > "$TMP/dispose_zwei_units/m.lyx" <<'EOF'
import k; import j;
type D = class extends B { c: int64; d: int64; e: int64; f: int64; };
fn main(): int64 {
  var i: int64 := 0; var diff: int64 := 0; var fehler: int64 := 0;
  var eFirst: int64 := 0; var dFirst: int64 := 0;
  while (i < 100) {
    var e: E := mkE(); e.w := i; var d: D := new D(); d.f := i; var b: B := new B(); b.a := i;
    if (i == 0) { eFirst := e as int64; dFirst := d as int64; }
    diff := diff + ((e as int64) - eFirst) + ((d as int64) - dFirst);
    if (e.w != i || d.f != i || b.a != i) { fehler := fehler + 1; }
    frei(e as B); frei(d as B); frei(b); i := i + 1;
  }
  PrintInt(diff); PrintInt(fehler); return 0;
}
EOF
# x86 nicht: dort ist der Fall schon vorher offen (Ableitung aus einer zweiten Unit).
fall dispose_zwei_units 00 "arm64 riscv64"

# Teil 3: Interfaces aus .lyu (x86 nahm die Slotnummern der Unit: Segfault).
mkdir -p "$TMP/ifc_zwei_units"
cat > "$TMP/ifc_zwei_units/a.lyx" <<'EOF'
unit a;
pub type IA = interface { fn A(): int64; };
pub type CA = class implements IA { fn A(): int64 { return 11; } };
pub fn mkA(): IA { var c: CA := new CA(); return c as IA; }
EOF
cat > "$TMP/ifc_zwei_units/b.lyx" <<'EOF'
unit b;
pub type IB = interface { fn B(): int64; };
pub type CB = class implements IB { fn B(): int64 { return 22; } };
pub fn mkB(): IB { var c: CB := new CB(); return c as IB; }
EOF
cat > "$TMP/ifc_zwei_units/m.lyx" <<'EOF'
import a; import b;
fn main(): int64 { var x: IA := mkA(); var y: IB := mkB(); PrintInt(x.A()); PrintInt(y.B()); return 0; }
EOF
fall ifc_zwei_units 1122

mkdir -p "$TMP/ifc_reihenfolge"
cat > "$TMP/ifc_reihenfolge/a.lyx" <<'EOF'
unit a;
pub type IA = interface { fn A(): int64; };
pub type CA = class implements IA { fn A(): int64 { return 11; } };
pub fn mkA(): IA { var c: CA := new CA(); return c as IA; }
EOF
cat > "$TMP/ifc_reihenfolge/b.lyx" <<'EOF'
unit b;
pub type IB = interface { fn B(): int64; };
pub type CB = class implements IB { fn B(): int64 { return 22; } };
pub fn mkB(): IB { var c: CB := new CB(); return c as IB; }
EOF
cat > "$TMP/ifc_reihenfolge/m.lyx" <<'EOF'
import b; import a;
fn main(): int64 { var y: IB := mkB(); var x: IA := mkA(); PrintInt(y.B()); PrintInt(x.A()); return 0; }
EOF
fall ifc_reihenfolge 2211

mkdir -p "$TMP/ifc_eigenes_interface"
cat > "$TMP/ifc_eigenes_interface/a.lyx" <<'EOF'
unit a;
pub type IA = interface { fn A(): int64; };
pub type CA = class implements IA { x: int64; fn A(): int64 { return 11 + self.x; } virtual fn V(): int64 { return 5; } };
pub fn mkA(): IA { var c: CA := new CA(); return c as IA; }
EOF
cat > "$TMP/ifc_eigenes_interface/m.lyx" <<'EOF'
import a;
type IM = interface { fn M(): int64; fn Q(): int64; };
type CM = class implements IM { fn M(): int64 { return 3; } fn Q(): int64 { return 4; } };
fn main(): int64 { var i: IM := (new CM()) as IM; PrintInt(i.M()); PrintInt(i.Q()); var x: IA := mkA(); PrintInt(x.A()); var c: CA := new CA(); PrintInt(c.V()); PrintInt(c.A()); return 0; }
EOF
fall ifc_eigenes_interface 3411511

mkdir -p "$TMP/ifc_virtuell"
cat > "$TMP/ifc_virtuell/a.lyx" <<'EOF'
unit a;
pub type B = class { virtual fn v(): int64 { return 1; } virtual fn w(): int64 { return 2; } };
pub type D = class extends B { override fn w(): int64 { return 7; } };
pub fn mk(): B { var d: D := new D(); return d as B; }
pub fn ruf(b: B): int64 { return b.v() * 10 + b.w(); }
EOF
cat > "$TMP/ifc_virtuell/m.lyx" <<'EOF'
import a;
type IM = interface { fn z(): int64; };
type C = class implements IM { fn z(): int64 { return 9; } };
type E = class extends D { override fn v(): int64 { return 4; } };
fn main(): int64 { PrintInt(ruf(mk())); PrintInt(ruf((new E()) as B)); var b: B := mk(); PrintInt(b.v()); PrintInt(b.w()); PrintInt(((new C()) as IM).z()); return 0; }
EOF
fall ifc_virtuell 1747179

mkdir -p "$TMP/ifc_programmklasse"
cat > "$TMP/ifc_programmklasse/a.lyx" <<'EOF'
unit a;
pub type IA = interface { fn A(): int64; };
pub fn ruf(i: IA): int64 { return i.A(); }
EOF
cat > "$TMP/ifc_programmklasse/m.lyx" <<'EOF'
import a;
type IM = interface { fn M(): int64; };
type CM = class implements IM, IA { fn M(): int64 { return 3; } fn A(): int64 { return 8; } };
fn main(): int64 { var c: CM := new CM(); PrintInt(ruf(c as IA)); PrintInt((c as IM).M()); return 0; }
EOF
fall ifc_programmklasse 83

mkdir -p "$TMP/ifc_private_klassen"
cat > "$TMP/ifc_private_klassen/a.lyx" <<'EOF'
unit a;
pub type IA = interface { fn A(): int64; };
type P = class implements IA { fn A(): int64 { return 31; } };
pub fn mk(): IA { var p: P := new P(); return p as IA; }
EOF
cat > "$TMP/ifc_private_klassen/b.lyx" <<'EOF'
unit b;
pub type IB = interface { fn B(): int64; };
type P = class implements IB { fn B(): int64 { return 32; } };
pub fn mkB(): IB { var p: P := new P(); return p as IB; }
EOF
cat > "$TMP/ifc_private_klassen/m.lyx" <<'EOF'
import a; import b;
fn main(): int64 { var x: IA := mk(); var y: IB := mkB(); PrintInt(x.A()); PrintInt(y.B()); return 0; }
EOF
fall ifc_private_klassen 3132

# Basisklasse aus einer Unit, Interface erst in der naechsten: x86 traf die virtuelle Methode.
mkdir -p "$TMP/ifc_abgeleitet_im_programm"
cat > "$TMP/ifc_abgeleitet_im_programm/a.lyx" <<'EOF'
unit a;
pub type IA = interface { fn A(): int64; };
pub type CA = class implements IA { fn A(): int64 { return 11; } virtual fn V(): int64 { return 5; } };
pub fn ruf(i: IA): int64 { return i.A(); }
pub fn rv(c: CA): int64 { return c.V(); }
EOF
cat > "$TMP/ifc_abgeleitet_im_programm/b.lyx" <<'EOF'
unit b;
pub type IB = interface { fn B(): int64; };
pub fn rufB(i: IB): int64 { return i.B(); }
EOF
cat > "$TMP/ifc_abgeleitet_im_programm/m.lyx" <<'EOF'
import a; import b;
type D = class extends CA implements IB { fn B(): int64 { return 20; } override fn V(): int64 { return 6; } };
fn main(): int64 { var d: D := new D(); PrintInt(ruf(d as IA)); PrintInt(rufB(d as IB)); PrintInt(rv(d)); PrintInt(d.V()); if (d is CA) { PrintInt(1); } return 0; }
EOF
fall ifc_abgeleitet_im_programm 1120661

mkdir -p "$TMP/ifc_abgeleitet_in_unit"
cat > "$TMP/ifc_abgeleitet_in_unit/j.lyx" <<'EOF'
unit j;
import k;
pub type IB = interface { fn B(): int64; };
pub type CB = class extends CA implements IB { override fn V(): int64 { return 6; } fn B(): int64 { return 2; } };
pub fn viaA(i: IA): int64 { return i.A(); }
pub fn viaB(i: IB): int64 { return i.B(); }
EOF
cat > "$TMP/ifc_abgeleitet_in_unit/k.lyx" <<'EOF'
unit k;
pub type IA = interface { fn A(): int64; };
pub type CA = class implements IA { x: int64; fn A(): int64 { return 11 + self.x; } virtual fn V(): int64 { return 5; } };
EOF
cat > "$TMP/ifc_abgeleitet_in_unit/m.lyx" <<'EOF'
import k; import j;
type IM = interface { fn M(): int64; };
type CM = class implements IM { fn M(): int64 { return 3; } };
fn main(): int64 {
  var c: CB := new CB();
  PrintInt(viaA(c as IA)); PrintInt(viaB(c as IB)); PrintInt(c.V()); PrintInt(((new CM()) as IM).M());
  var a: CA := new CA(); PrintInt(viaA(a as IA));
  return 0;
}
EOF
fall ifc_abgeleitet_in_unit 1126311

# Teil 1: pub var mit Laufzeit-Startwert: genau einmal, vor main, geteilter Speicher.
mkdir -p "$TMP/pubvar_laufzeit"
cat > "$TMP/pubvar_laufzeit/k.lyx" <<'EOF'
unit k;
pub var N: int64 := 0;
fn init(): int64 { PrintStr("i"); return 7; }
pub var V: int64 := init();
pub fn lies(): int64 { return V; }
pub fn setz(x: int64) { V := x; }
EOF
cat > "$TMP/pubvar_laufzeit/m.lyx" <<'EOF'
import k;
fn main(): int64 { PrintStr("m"); PrintInt(V); PrintInt(lies()); V := 3; PrintInt(lies()); setz(4); PrintInt(V); return 0; }
EOF
fall pubvar_laufzeit im7734

mkdir -p "$TMP/pubvar_zwei_units"
cat > "$TMP/pubvar_zwei_units/k.lyx" <<'EOF'
unit k;
pub type C = class { x: int64; };
fn neu(): C { PrintStr("k"); var c: C := new C(); c.x := 5; return c; }
pub var O: C := neu();
pub var F: f64 := 1.5 * 4.0;
EOF
cat > "$TMP/pubvar_zwei_units/j.lyx" <<'EOF'
unit j;
import k;
fn verd(): int64 { PrintStr("j"); return O.x * 2; }
pub var W: int64 := verd();
EOF
cat > "$TMP/pubvar_zwei_units/m.lyx" <<'EOF'
import k;
import j;
fn main(): int64 { PrintStr("m"); PrintInt(O.x); PrintInt(W); PrintInt(F as int64); O.x := 8; PrintInt(O.x); return 0; }
EOF
fall pubvar_zwei_units kjm51068

# Teil 1: generische Funktionen aus der .lyu, auch mit privaten Namen im Rumpf.
mkdir -p "$TMP/generisch"
cat > "$TMP/generisch/k.lyx" <<'EOF'
unit k;
fn seed(): int64 { return 40; }
pub fn id<T>(x: T): T { return x; }
pub var V: int64 := seed() + 2;
EOF
cat > "$TMP/generisch/m.lyx" <<'EOF'
import k;
fn main(): int64 { PrintInt(id<int64>(7)); PrintInt(V); return 0; }
EOF
fall generisch 742

mkdir -p "$TMP/generisch_privat"
cat > "$TMP/generisch_privat/k.lyx" <<'EOF'
unit k;
type P = struct { a: int64; b: int64; };
con BASIS: int64 := 100;
var zaehler: int64 := 0;
fn priv(x: int64): int64 { zaehler += 1; return x + BASIS + zaehler; }
pub fn inner<T>(x: T): T { return x; }
pub fn aussen<T>(x: T): int64 { var p: P; p.a := inner<T>(x) as int64; p.b := priv(p.a); return p.b; }
EOF
cat > "$TMP/generisch_privat/m.lyx" <<'EOF'
import k;
fn main(): int64 { PrintInt(aussen<int64>(1)); PrintStr(" "); PrintInt(aussen<uint8>(2)); PrintStr(" "); PrintStr(inner<pchar>("z"c)); return 0; }
EOF
fall generisch_privat "102 104 z"

exit $FAIL
