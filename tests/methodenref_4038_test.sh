#!/usr/bin/env bash
# tests/methodenref_4038_test.sh — #4038: Methodenreferenzen mit f64-, bool- und
# Struct-Rueckgabe und das Weitergeben von `var u := o.M`.
#
# Gemessen wird der WERT je Ablage (Local, Kopie, Parameter, Modulvariable, Feld,
# Erfassung, Funktionsergebnis; benannter und inline `method(..)`-Typ) auf x86_64,
# arm64 und riscv64. Vorher: x86 lieferte bei f64 9223372036854775807, stuerzte bei
# Struct ab und brach `var u := o.M` beim Weitergeben mit #2133 ab; arm64/riscv64
# stuerzten bei `var z := gib(b)` mit inline `method(..)`-Rueckgabe ab. Ein
# `fn(..)`-Ziel wies x86 nicht ab (SIGSEGV).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

cat > "$TMP/m.lyx" <<'LYX'
type S = struct { a: int64; b: int64; c: int64; };
type TF = method(int64): f64;
type TB = method(int64): bool;
type TS = method(int64): S;
type TI = method(int64): int64;
type B = class { k: int64;
  fn f(x: int64): f64 { var r: f64 := x as f64; return r * 1.5; }
  fn b(x: int64): bool { return x > self.k; }
  fn s(x: int64): S { var v: S; v.a := x; v.b := x + 1; v.c := self.k; return v; }
  virtual fn i(x: int64): int64 { return x + self.k; } };
type H = class { f: TF; b: TB; s: TS; i: TI; };
var gf: TF; var gb: TB; var gs: TS; var gi: TI;
fn p(x: int64) { PrintInt(x); PrintStr(" "c); }
fn pz(v: S) { p(v.a * 100 + v.b * 10 + v.c); }
fn pb(x: bool) { if (x) { p(1); } else { p(0); } }
fn plus(x: int64): int64 { return x + 1000; }
fn wf(q: TF) { var r: f64 := q(4); p((r * 10.0) as int64); }
fn wif(q: method(int64): f64) { var r: f64 := q(4); p((r * 10.0) as int64); }
fn gibf(o: B): TF { var u := o.f; return u; }
fn ginf(o: B): method(int64): f64 { var u := o.f; return u; }
fn wb(q: TB) { var r: bool := q(4); pb(r); }
fn wib(q: method(int64): bool) { var r: bool := q(4); pb(r); }
fn gibb(o: B): TB { var u := o.b; return u; }
fn ginb(o: B): method(int64): bool { var u := o.b; return u; }
fn ws(q: TS) { var r: S := q(4); pz(r); }
fn wis(q: method(int64): S) { var r: S := q(4); pz(r); }
fn gibs(o: B): TS { var u := o.s; return u; }
fn gins(o: B): method(int64): S { var u := o.s; return u; }
fn wi(q: TI) { var r: int64 := q(4); p(r); }
fn wii(q: method(int64): int64) { var r: int64 := q(4); p(r); }
fn gibi(o: B): TI { var u := o.i; return u; }
fn gini(o: B): method(int64): int64 { var u := o.i; return u; }
type T9 = method(int64, int64, int64, int64, int64, int64, int64): S;
type C = class { k: int64; fn n(a: int64, b: int64, c: int64, d: int64, e: int64, f: int64, g: int64): S { var v: S; v.a := a; v.b := g; v.c := self.k; return v; } };
type H9 = class { n: T9; }; var g9: T9;
fn main(): int64 {
  var o: B := new B(); o.k := 3; var h: H := new H();
  { var m: TF := o.f; { var r: f64 := m(4); p((r * 10.0) as int64); } var z := m; { var r: f64 := z(4); p((r * 10.0) as int64); } wf(m); var c := fn(): int64 { { var r: f64 := m(4); p((r * 10.0) as int64); } { var r: f64 := z(4); p((r * 10.0) as int64); } return 0; }; c(); }
  { var m: method(int64): f64 := o.f; { var r: f64 := m(4); p((r * 10.0) as int64); } wif(o.f); }
  { gf := o.f; { var r: f64 := gf(4); p((r * 10.0) as int64); } var z := gf; { var r: f64 := z(4); p((r * 10.0) as int64); } }
  h.f := o.f; { var r: f64 := h.f(4); p((r * 10.0) as int64); }
  { var u := o.f; { var r: f64 := u(4); p((r * 10.0) as int64); } wf(u); gf := u; { var r: f64 := gf(4); p((r * 10.0) as int64); } h.f := u; { var r: f64 := h.f(4); p((r * 10.0) as int64); } var c := fn(): int64 { wf(u); { var r: f64 := u(4); p((r * 10.0) as int64); } return 0; }; c(); }
  { var m: TF := gibf(o); { var r: f64 := m(4); p((r * 10.0) as int64); } var z := gibf(o); { var r: f64 := z(4); p((r * 10.0) as int64); } var y := ginf(o); { var r: f64 := y(4); p((r * 10.0) as int64); } }
  { var m: TB := o.b; { var r: bool := m(4); pb(r); } var z := m; { var r: bool := z(4); pb(r); } wb(m); var c := fn(): int64 { { var r: bool := m(4); pb(r); } { var r: bool := z(4); pb(r); } return 0; }; c(); }
  { var m: method(int64): bool := o.b; { var r: bool := m(4); pb(r); } wib(o.b); }
  { gb := o.b; { var r: bool := gb(4); pb(r); } var z := gb; { var r: bool := z(4); pb(r); } }
  h.b := o.b; { var r: bool := h.b(4); pb(r); }
  { var u := o.b; { var r: bool := u(4); pb(r); } wb(u); gb := u; { var r: bool := gb(4); pb(r); } h.b := u; { var r: bool := h.b(4); pb(r); } var c := fn(): int64 { wb(u); { var r: bool := u(4); pb(r); } return 0; }; c(); }
  { var m: TB := gibb(o); { var r: bool := m(4); pb(r); } var z := gibb(o); { var r: bool := z(4); pb(r); } var y := ginb(o); { var r: bool := y(4); pb(r); } }
  { var m: TS := o.s; { var r: S := m(4); pz(r); } var z := m; { var r: S := z(4); pz(r); } ws(m); var c := fn(): int64 { { var r: S := m(4); pz(r); } { var r: S := z(4); pz(r); } return 0; }; c(); }
  { var m: method(int64): S := o.s; { var r: S := m(4); pz(r); } wis(o.s); }
  { gs := o.s; { var r: S := gs(4); pz(r); } var z := gs; { var r: S := z(4); pz(r); } }
  h.s := o.s; { var r: S := h.s(4); pz(r); }
  { var u := o.s; { var r: S := u(4); pz(r); } ws(u); gs := u; { var r: S := gs(4); pz(r); } h.s := u; { var r: S := h.s(4); pz(r); } var c := fn(): int64 { ws(u); { var r: S := u(4); pz(r); } return 0; }; c(); }
  { var m: TS := gibs(o); { var r: S := m(4); pz(r); } var z := gibs(o); { var r: S := z(4); pz(r); } var y := gins(o); { var r: S := y(4); pz(r); } }
  { var m: TI := o.i; { var r: int64 := m(4); p(r); } var z := m; { var r: int64 := z(4); p(r); } wi(m); var c := fn(): int64 { { var r: int64 := m(4); p(r); } { var r: int64 := z(4); p(r); } return 0; }; c(); }
  { var m: method(int64): int64 := o.i; { var r: int64 := m(4); p(r); } wii(o.i); }
  { gi := o.i; { var r: int64 := gi(4); p(r); } var z := gi; { var r: int64 := z(4); p(r); } }
  h.i := o.i; { var r: int64 := h.i(4); p(r); }
  { var u := o.i; { var r: int64 := u(4); p(r); } wi(u); gi := u; { var r: int64 := gi(4); p(r); } h.i := u; { var r: int64 := h.i(4); p(r); } var c := fn(): int64 { wi(u); { var r: int64 := u(4); p(r); } return 0; }; c(); }
  { var m: TI := gibi(o); { var r: int64 := m(4); p(r); } var z := gibi(o); { var r: int64 := z(4); p(r); } var y := gini(o); { var r: int64 := y(4); p(r); } }
  var mf: TF := o.f; p((mf(4) * 10.0) as int64); gf := o.f; p((gf(4) * 10.0) as int64); h.f := o.f; p((h.f(4) * 10.0) as int64); h.b := o.b; pb(h.b(4));
  var q: C := new C(); q.k := 5; g9 := q.n; pz(g9(1,0,0,0,0,0,7)); var h9: H9 := new H9(); h9.n := q.n; pz(h9.n(2,0,0,0,0,0,8));
  return 0;
}
LYX
SOLL="60 60 60 60 60 60 60 60 60 60 60 60 60 60 60 60 60 60 60 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 453 453 453 453 453 453 453 453 453 453 453 453 453 453 453 453 453 453 453 7 7 7 7 7 7 7 7 7 7 7 7 7 7 7 7 7 7 7 60 60 60 1 175 285 "
# `var u := o.M` nimmt auf x86 danach weiter eine blanke Funktion oder ein Lambda auf.
cat > "$TMP/v.lyx" <<'LYX'
type TM = method(int64): int64;
type H = class { f: TM; };
var gm: TM;
type B = class { fn g(x: int64): int64 { return 40 + x; } };
fn plus(x: int64): int64 { return x + 1000; }
fn main(): int64 { var b: B := new B(); var u := b.g; PrintInt(u(1)); u := plus; PrintInt(u(1));
  u := fn(x: int64): int64 { return x + 9; }; PrintInt(u(1));
  var h: H := new H(); gm := plus; h.f := plus; PrintInt(gm(2)); PrintInt(h.f(3)); return 0; }
LYX

for ziel in x86_64 arm64 riscv64; do
  q=""; z=""
  [ $ziel = arm64 ] && { q="${QEMU_ARM64:-qemu-fehlt}"; z=--target=arm64; }
  [ $ziel = riscv64 ] && { q="${QEMU_RISCV64:-qemu-fehlt}"; z=--target=riscv64; }
  [ -z "$q" ] || command -v "$q" >/dev/null || { echo "SKIP $ziel: qemu fehlt"; continue; }
  (cd "$TMP" && "$LYXC" m.lyx --std-path="$ROOT" $z -o m_$ziel > m_$ziel.log 2>&1) \
    || { fail "$ziel uebersetzt nicht: $(grep -m2 -i error "$TMP/m_$ziel.log")"; continue; }
  ist="$(cd "$TMP" && timeout 60 $q ./m_$ziel 2>&1)"; rc=$?
  [ $rc = 0 ] && [ "$ist" = "$SOLL" ] || fail "$ziel rc=$rc '$ist'"
done
(cd "$TMP" && "$LYXC" v.lyx --std-path="$ROOT" -o v > v.log 2>&1) || fail "u uebersetzt nicht"
ist="$(cd "$TMP" && timeout 60 ./v 2>&1)"; [ "$ist" = "4110011010021003" ] || fail "u := plus/lambda '$ist'"

# Ein fn(..)-Ziel traegt keinen Empfaenger; closure(..) nimmt ihn (Gegenseite).
mkdir -p "$TMP/u"
printf 'pub fn rf(m: fn(int64): int64): int64 { return m(1); }\npub type C = class { fn cm(m: fn(int64): int64): int64 { return m(1); } };\n' > "$TMP/u/rf.lyx"
H='type TM = method(int64): int64;
type G = class { m: TM; };
type L = class { fn cm(m: fn(int64): int64): int64 { return m(1); } };
type A = class { g: G; };
type G2 = class extends G { z: int64; };
type O = class { t: TM; fn gibM(): TM { return self.t; } };
type F = fn(int64): int64;
type B = class { fn g(x: int64): int64 { return 40 + x; } };
type H = class { f: fn(int64): int64; };
fn lf(m: fn(int64): int64): int64 { return m(1); }
fn rc(m: closure(int64): int64): int64 { return m(1); }
fn plus(x: int64): int64 { return x; }
fn gib(b: B): TM { var o := b.g; return o; }'
n=0
while IFS= read -r rumpf; do
  n=$((n+1))
  printf '%s\nfn main(): int64 { var b: B := new B(); var t: TM := b.g; var u := b.g; %s return 0; }\n' "$H" "$rumpf" > "$TMP/a$n.lyx"
  if (cd "$TMP" && "$LYXC" a$n.lyx --std-path="$ROOT" -o a$n > a$n.log 2>&1); then fail "angenommen: $rumpf"
  elif ! grep -q "Methodenzeiger als Argument" "$TMP/a$n.log"; then fail "$rumpf: $(grep -m2 -i error "$TMP/a$n.log")"; fi
done <<'ZEILEN'
PrintInt(lf(t));
PrintInt(lf(u));
PrintInt(lf(b.g));
var f: fn(int64): int64 := t;
var f: F := u;
var f: fn(int64): int64 := plus; f := t;
var h: H := new H(); h.f := t;
var g: G := new G(); g.m := t; PrintInt(lf(g.m));
PrintInt(lf(gib(b)));
var l: L := new L(); PrintInt(l.cm(t));
var a: A := new A(); var ag: G := new G(); a.g := ag; ag.m := t; PrintInt(lf(a.g.m));
var g2: G2 := new G2(); g2.m := t; PrintInt(lf(g2.m));
var o: O := new O(); o.t := t; PrintInt(lf(o.gibM()));
ZEILEN
printf '%s\ntype S = class { m: TM; fn go(): int64 { return lf(self.m); } };\nfn main(): int64 { return 0; }\n' "$H" > "$TMP/s.lyx"
if (cd "$TMP" && "$LYXC" s.lyx --std-path="$ROOT" -o s > s.log 2>&1); then fail "lf(self.m) angenommen"
elif ! grep -q "Methodenzeiger als Argument" "$TMP/s.log"; then fail "self.m: $(grep -m2 -i error "$TMP/s.log")"; fi
printf 'import u.rf;\n%s\nfn main(): int64 { var b: B := new B(); var t: TM := b.g; return rf(t); }\n' "$H" > "$TMP/i.lyx"
if (cd "$TMP" && "$LYXC" i.lyx --std-path="$ROOT" -o i > i.log 2>&1); then fail "importiertes fn(..) angenommen"
elif ! grep -q "Methodenzeiger als Argument" "$TMP/i.log"; then fail "import: $(grep -m2 -i error "$TMP/i.log")"; fi
printf '%s\nfn main(): int64 { var b: B := new B(); var t: TM := b.g; var u := b.g; PrintInt(rc(t)); PrintInt(rc(u)); return 0; }\n' "$H" > "$TMP/c.lyx"
(cd "$TMP" && "$LYXC" c.lyx --std-path="$ROOT" -o c > c.log 2>&1) || fail "closure(..) abgewiesen: $(grep -m2 -i error "$TMP/c.log")"
ist="$(cd "$TMP" && timeout 60 ./c 2>&1)"; [ "$ist" = "4141" ] || fail "closure(..) '$ist'"

printf 'import u.rf;\n%s\nfn main(): int64 { var b: B := new B(); var t: TM := b.g; var c: C := new C(); return c.cm(t); }\n' "$H" > "$TMP/k.lyx"
if (cd "$TMP" && "$LYXC" k.lyx --std-path="$ROOT" -o k > k.log 2>&1); then fail "importierte Methode mit fn(..) angenommen"
elif ! grep -q "Methodenzeiger als Argument" "$TMP/k.log"; then fail "importierte Methode: $(grep -m2 -i error "$TMP/k.log")"; fi

# Wechselnde Empfaenger an EINER Stelle: wiederkehrende Paare belegen nur einmal
# (vorher je Wechsel ein Satz: 4 Mio. Wechsel = ueber 60 MB). Auch als closure-Wert,
# und die gehaltene Referenz behaelt ihr Ziel.
cat > "$TMP/w.lyx" <<'LYX'
type TM = method(int64): int64;
type B = class { k: int64; fn v(x: int64): int64 { return x + self.k; } };
fn rc(m: closure(int64): int64): int64 { return m(0); }
fn main(): int64 {
  var o: B[5]; var i: int64 := 0;
  while (i < 5) { var n: B := new B(); n.k := i; o[i] := n; i := i + 1; }
  var alt: TM; var s: int64 := 0; i := 0;
  while (i < 2000000) { var r: B := o[i % 5]; var t: TM := r.v; if (i == 1) { alt := t; } s := s + t(0) + rc(r.v); i := i + 1; }
  PrintInt(s + alt(100));
  return 0;
}
LYX
for ziel in x86_64 arm64 riscv64; do
  q=""; z=""
  [ $ziel = arm64 ] && { q="${QEMU_ARM64:-qemu-fehlt}"; z=--target=arm64; }
  [ $ziel = riscv64 ] && { q="${QEMU_RISCV64:-qemu-fehlt}"; z=--target=riscv64; }
  [ -z "$q" ] || command -v "$q" >/dev/null || continue
  (cd "$TMP" && "$LYXC" w.lyx --std-path="$ROOT" $z -o w_$ziel > w_$ziel.log 2>&1) \
    || { fail "$ziel w uebersetzt nicht: $(grep -m2 -i error "$TMP/w_$ziel.log")"; continue; }
  ist="$(cd "$TMP" && /usr/bin/time -o kb -f %M timeout 120 $q ./w_$ziel 2>&1)"; rc=$?
  [ $rc = 0 ] && [ "$ist" = 8000101 ] || fail "$ziel w rc=$rc '$ist'"
  kb="$(tail -1 "$TMP/kb")"
  [ "$kb" -lt 40000 ] || fail "$ziel w: $kb kB (Satz je Empfaengerwechsel)"
done

# Mehr verschiedene Paare als die Tabelle Plaetze hat (4096): jede Referenz trifft ihr
# eigenes Objekt -- ueber Sondieren und den Weg "Tabelle voll". Zwei Durchgaenge.
cat > "$TMP/v2.lyx" <<'LYX'
type TM = method(int64): int64;
type B = class { k: int64; fn v(x: int64): int64 { return x + self.k; } };
type H = class { m: TM; c: int64; };
fn rc(m: closure(int64): int64): int64 { return m(0); }
fn main(): int64 {
  var h: H[20000]; var o: B[20000]; var i: int64 := 0;
  while (i < 20000) { var n: B := new B(); n.k := i; o[i] := n; var e: H := new H(); h[i] := e; i := i + 1; }
  var s: int64 := 0; var runde: int64 := 0;
  while (runde < 2) {
    i := 0;
    while (i < 20000) { var r: B := o[i]; var e: H := h[i]; e.m := r.v; s := s + rc(r.v); i := i + 1; }
    i := 0;
    while (i < 20000) { var e: H := h[i]; s := s + e.m(1); i := i + 1; }
    runde := runde + 1;
  }
  PrintInt(s);
  return 0;
}
LYX
for ziel in x86_64 arm64 riscv64; do
  q=""; z=""
  [ $ziel = arm64 ] && { q="${QEMU_ARM64:-qemu-fehlt}"; z=--target=arm64; }
  [ $ziel = riscv64 ] && { q="${QEMU_RISCV64:-qemu-fehlt}"; z=--target=riscv64; }
  [ -z "$q" ] || command -v "$q" >/dev/null || continue
  (cd "$TMP" && "$LYXC" v2.lyx --std-path="$ROOT" $z -o g_$ziel > g_$ziel.log 2>&1) \
    || { fail "$ziel v2 uebersetzt nicht: $(grep -m2 -i error "$TMP/g_$ziel.log")"; continue; }
  ist="$(cd "$TMP" && timeout 120 $q ./g_$ziel 2>&1)"; rc=$?
  [ $rc = 0 ] && [ "$ist" = 800000000 ] || fail "$ziel v2 rc=$rc '$ist'"
done

# LyxOS: closure-Wert aus Methodenreferenz wird uebersetzt (Wirkung nur auf dem Kern
# messbar: tools/lyxos_lyxc_version.sh mit LYX_LBF).
cat > "$TMP/y.lyx" <<'LYX'
type B = class { k: int64; fn v(x: int64): int64 { return x + self.k; } };
fn rc(m: closure(int64): int64): int64 { return m(1); }
fn main(): int64 { var a: B := new B(); a.k := 10; return rc(a.v); }
LYX
(cd "$TMP" && "$LYXC" y.lyx --std-path="$ROOT" --target=lyxos -o y.lbf > y.log 2>&1) || fail "lyxos: $(grep -m2 -i error "$TMP/y.log")"

# Regression #4038: Aufruf ueber einen method-/fn-Wert wandelt ein Ganzzahl-Literal an f64
# wie der direkte Aufruf (vorher still 0.0). Zwei Operationen, denn x*25.0 allein war beim
# importierten Alias zufaellig richtig (Bitmuster 3 ist eine denormale Zahl).
mkdir -p "$TMP/g"
printf 'unit sigm;\npub type XF = fn(f64): f64;\npub type XM = method(f64): f64;\npub type XI = method(int64): int64;\n' > "$TMP/g/sigm.lyx"
printf 'unit cl;\npub type C = class { fn h(x: f64): f64 { return x + 0.5; } };\n' > "$TMP/g/cl.lyx"
cat > "$TMP/g/plus.lyx" <<'LYX'
import sigm;
type M = method(f64): f64;
type F = fn(f64): f64;
type MI = method(int64): int64;
type G = method(int64, f64, int64, f64, int64, f64, int64, f64): f64;
type R = struct { a: f64; b: f64; c: f64; };
type MR = method(f64): R;
type S = struct { f: F; g: fn(f64): f64; };
type B = class {
  m: M; x: XM; inl: method(f64): f64;
  fn h(x: f64): f64 { return x + 0.5; }
  fn i(x: int64): int64 { return x + 1; }
  fn g(a: int64, b: f64, c: int64, d: f64, e: int64, f: f64, g: int64, h: f64): f64 {
    return (a as f64) + b * 10.0 + (c as f64) * 100.0 + d * 1000.0 + (e as f64) * 10000.0 + f * 100000.0 + (g as f64) * 1000000.0 + h * 10000000.0; }
  fn r(x: f64): R { var r: R; r.a := x + 0.5; r.b := x * 25.0; return r; }
};
fn d(x: f64): f64 { return x + 0.5; }
var gm: M;
fn p(v: f64) { PrintLn(v); }
fn pn(v: int64) { PrintInt(v); PrintStr(" "c); }
var gf: F;
var gi: method(f64): f64;
var gx: XM;
var gxf: XF;
fn pm(f: M) { p(f(3)); p(f(3) * 2.0); }
fn pi(f: method(f64): f64) { p(f(3)); }
fn px(f: XM, g: XF) { p(f(3)); p(g(3)); }
fn gib(b: B): M { return b.h; }
fn main(): int64 {
  var b: B := new B();
  var k: f64 := 3.0;
  PrintLn("lokal"); var f: M := b.h; p(f(3)); p(f(k)); p(f(f(3)));
  PrintLn("inline"); var fi: method(f64): f64 := b.h; p(fi(3));
  PrintLn("ref"); var u := b.h; p(u(3));
  PrintLn("kopie"); var z := f; p(z(3));
  PrintLn("fnname"); var fd := d; p(fd(3));
  PrintLn("param"); pm(b.h); pi(b.h);
  PrintLn("global"); gm := b.h; p(gm(3)); gf := d; p(gf(3)); gi := b.h; p(gi(3));
  PrintLn("feld"); b.m := b.h; p(b.m(3)); b.inl := b.h; p(b.inl(3));
  var s: S; s.f := d; s.g := d; p(s.f(3)); p(s.g(3));
  PrintLn("array"); var a: M[2]; a[0] := b.h; p(a[0](3)); var af: F[2]; af[0] := d; p(af[0](3));
  PrintLn("ergebnis"); var q := gib(b); p(q(3));
  PrintLn("erfasst"); var cl: closure(): f64 := fn(): f64 { return f(3); }; p(cl());
  PrintLn("import"); var x: XM := b.h; p(x(3)); var xf: XF := d; p(xf(3)); p(xf(3) + 1.0);
  px(b.h, d); gx := b.h; p(gx(3)); gxf := d; p(gxf(3)); b.x := b.h; p(b.x(3));
  PrintLn("int"); var mi: MI := b.i; var n: int64 := 3; pn(mi(3)); pn(mi(n)); var xi: XI := b.i; pn(xi(n));
  PrintLn("stapel"); var gg: G := b.g; p(gg(1, 2, 3, 4, 5, 6, 7, 8));
  PrintLn("struct"); var mr: MR := b.r; var rr: R := mr(3); p(rr.a); p(rr.b);
  return 0;
}
LYX
sed 's/return x + 0\.5;/return x * 25.0;/; s/r\.a := x + 0\.5;/r.a := x * 25.0;/' "$TMP/g/plus.lyx" > "$TMP/g/mal.lyx"
printf 'import cl;\ntype M = method(f64): f64;\nfn main(): int64 { var c: C := new C(); var u := c.h; var a: f64 := u(3); PrintLn(a); var f: M := c.h; var r: f64 := f(3); PrintLn(r); return 0; }\n' > "$TMP/g/kl.lyx"
w() { local i; for ((i=0;i<$2;i++)); do printf '%s ' "$1"; done; }
soll() {  # $1 = Ergebnis, $2 = f(f(3)), $3 = Ergebnis+1, $4 = f(3)*2, $5 = Array-Abschnitt
  printf 'lokal %s%sinline %sref %skopie %sfnname %sparam %s%s%sglobal %sfeld %s%sergebnis %serfasst %simport %s%s%s%sint 4 4 4 stapel 87654321.000000 struct %s75.000000 ' \
    "$(w $1 2)" "$2 " "$1 " "$1 " "$1 " "$1 " "$1 " "$4 " "$1 " "$(w $1 3)" "$(w $1 4)" "$5" "$1 " "$1 " "$(w $1 2)" "$3 " "$(w $1 5)" "" "$1 "
}
for ziel in x86_64 arm64 riscv64; do
  q=""; z=""; arr=""
  [ $ziel = arm64 ] && { q="${QEMU_ARM64:-qemu-fehlt}"; z=--target=arm64; }
  [ $ziel = riscv64 ] && { q="${QEMU_RISCV64:-qemu-fehlt}"; z=--target=riscv64; }
  [ -z "$q" ] || command -v "$q" >/dev/null || continue
  for op in plus mal; do
    src=$op.lyx
    # Array aus Methodenzeigern kennt der IR-Weg nicht (meldet laut).
    [ $ziel = x86_64 ] || { grep -v 'PrintLn("array")' "$TMP/g/$op.lyx" > "$TMP/g/ir_$op.lyx"; src=ir_$op.lyx; }
    (cd "$TMP/g" && "$LYXC" $src --std-path="$ROOT" -I . $z -o p_$ziel > p.log 2>&1) \
      || { fail "$ziel $op uebersetzt nicht: $(grep -m2 -i error "$TMP/g/p.log")"; continue; }
    ist="$(cd "$TMP/g" && timeout 60 $q ./p_$ziel 2>&1 | tr '\n' ' ')"
    [ $ziel = x86_64 ] && arr="array 3.500000 3.500000 "
    [ $ziel = x86_64 ] && [ $op = mal ] && arr="array 75.000000 75.000000 "
    if [ $op = plus ]; then e="$(soll 3.500000 4.000000 4.500000 7.000000 "$arr")"
    else e="$(soll 75.000000 1875.000000 76.000000 150.000000 "$arr")"; fi
    [ "$ist" = "$e" ] || fail "$ziel $op '$ist' soll '$e'"
  done
done
(cd "$TMP/g" && "$LYXC" kl.lyx --std-path="$ROOT" -I . -o kl > kl.log 2>&1) || fail "importierte Klasse uebersetzt nicht"
ist="$(cd "$TMP/g" && timeout 60 ./kl 2>&1 | tr '\n' ' ')"; [ "$ist" = "3.500000 3.500000 " ] || fail "importierte Klasse '$ist'"
# Eine int-Variable an f64 weist auch der Weg ueber den Wert ab, wie der direkte Aufruf.
G='import sigm;
type M = method(f64): f64;
type S = struct { f: fn(f64): f64; };
type B = class { m: M; fn h(x: f64): f64 { return x + 0.5; } };
fn d(x: f64): f64 { return x + 0.5; }'
n=0
while IFS= read -r rumpf; do
  n=$((n+1))
  printf '%s\nfn main(): int64 { var b: B := new B(); var n: int64 := 3; %s return 0; }\n' "$G" "$rumpf" > "$TMP/g/n$n.lyx"
  if (cd "$TMP/g" && "$LYXC" n$n.lyx --std-path="$ROOT" -I . -o n$n > n.log 2>&1); then fail "int angenommen: $rumpf"
  elif ! grep -q "f64 erwartet, int64 gegeben" "$TMP/g/n.log"; then fail "$rumpf: $(grep -m2 -i error "$TMP/g/n.log")"; fi
done <<'ZEILEN'
var f: M := b.h; PrintLn(f(n));
b.m := b.h; PrintLn(b.m(n));
var s: S; s.f := d; PrintLn(s.f(n));
var a: M[2]; a[0] := b.h; PrintLn(a[0](n));
var c: closure(f64): f64 := fn(x: f64): f64 { return x; }; PrintLn(c(n));
var f: XF := d; PrintLn(f(n));
var f: XM := b.h; PrintLn(f(n));
ZEILEN

# Wo sema die Parametertypen nicht sieht (importierter Alias, `var f := d`): jeder Ganzzahlausdruck
# wird abgewiesen, Gleitkommaausdruecke gehen durch.
E='import sigm;
type O = class { k: int64; };
fn zahl(): int64 { return 3; }
fn d(x: f64): f64 { return x + 0.5; }'
n=0
for a in 'n + 1' '-n' 'o.k' 'a[0]' 'zahl()'; do
  for decl in 'var f: XF := d;' 'var f := d;'; do
    n=$((n+1))
    printf '%s\nfn main(): int64 { var o: O := new O(); var a: int64[2]; a[0] := 3; var n: int64 := 3; %s var r: f64 := f(%s); return 0; }\n' "$E" "$decl" "$a" > "$TMP/g/e$n.lyx"
    for z in "" --target=arm64; do
      if (cd "$TMP/g" && "$LYXC" e$n.lyx --std-path="$ROOT" -I . $z -o e > e.log 2>&1); then fail "angenommen: $decl f($a) $z"
      elif ! grep -q "f64 erwartet, int64 gegeben" "$TMP/g/e.log"; then fail "f($a): $(grep -m2 -i error "$TMP/g/e.log")"; fi
    done
  done
done
# `var m := 3` -- nur x86-64 weist es ab.
printf '%s\nfn main(): int64 { var m := 3; var f: XF := d; var r: f64 := f(m); return 0; }\n' "$E" > "$TMP/g/em.lyx"
(cd "$TMP/g" && "$LYXC" em.lyx --std-path="$ROOT" -I . -o em > em.log 2>&1) && fail "int-Variable ohne Typangabe angenommen"
# Der Local-Index wird wiederverwendet: die f64-Maske des ersten Blocks darf nicht am zweiten haengen.
cat > "$TMP/g/alt.lyx" <<'LYX'
type B = class { fn h(x: f64): f64 { return x + 0.5; } fn i(x: int64): int64 { return x + 1; } };
fn main(): int64 { var b: B := new B();
  { var u := b.h; var r: f64 := u(3); PrintLn(r); }
  { var u := b.i; var r: int64 := u(3); PrintInt(r); }
  return 0; }
LYX
for ziel in x86_64 arm64 riscv64; do
  q=""; z=""
  [ $ziel = arm64 ] && { q="${QEMU_ARM64:-qemu-fehlt}"; z=--target=arm64; }
  [ $ziel = riscv64 ] && { q="${QEMU_RISCV64:-qemu-fehlt}"; z=--target=riscv64; }
  [ -z "$q" ] || command -v "$q" >/dev/null || continue
  for p in alt:'3.500000 4' kl:'3.500000 3.500000 '; do
    (cd "$TMP/g" && "$LYXC" ${p%%:*}.lyx --std-path="$ROOT" -I . $z -o q > q.log 2>&1) \
      || { fail "$ziel ${p%%:*}: $(grep -m2 -i error "$TMP/g/q.log")"; continue; }
    ist="$(cd "$TMP/g" && timeout 60 $q ./q 2>&1 | tr '\n' ' ')"; [ "$ist" = "${p#*:}" ] || fail "$ziel ${p%%:*} '$ist'"
  done
done

[ $FAIL = 0 ] && echo "PASS: Methodenreferenzen (#4038)"
exit $FAIL
