#!/usr/bin/env bash
# tests/arena_alias_4148_test.sh -- #4148: die Gegenseite zur Freigabe. Jede Form, in der
# ein Element (oder ein Teil davon) seinen Block ueberlebt, wird nach weiteren
# Belegungen gleicher Groesse gelesen: eine zu fruehe Freigabe zeigt sich am Wert.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/fall_ziele.sh"
quelle alias m.lyx <<'LYX'
type P = struct { x: int64; y: int64; z: int64; w: int64; };
type I = struct { v: int64; u: int64; };
type O = struct { sub: I; k: int64; };
type M = struct { x: int64; y: int64; z: int64; w: int64;
  fn get(): int64 { return self.x; }
  fn me(): M { return self; }
  fn merk(): int64 { gm := self; return self.x; }
  fn adr(): int64 { return self as int64; }
};
type H = class { p: P; };
var gp: P;
var gm: M;
var gi: I;
var ga: [2]P;
var fehler: int64 := 0;
fn soll(a: int64, b: int64) { if (a != b) { fehler := fehler + 1; PrintInt(a); PrintStr("!="c); PrintInt(b); PrintStr(" "c); } }
fn behalt(p: P): int64 { gp := p; ga[1] := p; return p.x; }
fn durch(p: P): P { return p; }
fn ins(h: H, p: P) { h.p := p; }
fn inm(m: M): M { return m; }
fn muell(i: int64) { var a: [4]P; var k: int64 := 0; while (k < 4) { a[k].x := 0 - 7; a[k].y := 0 - 7; a[k].w := 0 - 7; k := k + 1; } var m: [4]M; m[1].x := 0 - 7; var o: [4]O; o[0].sub.v := 0 - 7; o[1].sub.v := 0 - 7; soll(a[3].x + m[1].x + o[0].sub.v, 0 - 21); }
fn elem(i: int64): P { var a: [4]P; a[1].x := i; a[1].w := i + 1; return a[1]; }
fn melem(i: int64): M { var a: [4]M; a[2].x := i; return a[2]; }
fn arg(i: int64): int64 { var a: [4]P; a[1].x := i; var r: int64 := behalt(a[1]); return r; }
fn dur(i: int64): P { var a: [4]P; a[0].x := i; var q: P := durch(a[0]); return q; }
fn kla(h: H, i: int64) { var a: [4]P; a[3].x := i; ins(h, a[3]); }
fn zuw(i: int64): int64 { var z: P; if (i >= 0) { var a: [4]P; a[2].x := i; z := a[2]; a[2].x := 0; } muell(i); return z.x; }
fn kop(i: int64): int64 { var a: [4]P; var s: P; s.x := i + 3; a[0].x := i; a[1] := a[0]; a[0].x := 1; a[2] := s; s.x := 0; a[3] := durch(a[2]); return a[1].x * 1000000 + a[2].x * 1000 + a[3].x; }
fn meth(i: int64): int64 { var a: [4]M; a[1].x := i; a[2].x := i + 1; var q: M := a[2].me(); var r: int64 := a[1].merk(); return r * 1000000 + q.x * 1000 + a[1].get(); }
// `self` als Adresse hinaus (x86 hat vor x einen 8-Byte-Kopf, die IR-Ziele nicht).
fn sadr(i: int64): int64 { var a: [4]M; a[1].x := i; return a[1].adr(); }
fn margm(i: int64): M { var a: [4]M; a[3].x := i; return inm(a[3]); }
fn tief(i: int64): int64 { var out: I; if (i >= 0) { var a: [2]O; a[0].sub.v := i; out := a[0].sub; } muell(i); return out.v; }
fn tiefg(i: int64) { var a: [2]O; a[1].sub.v := i; gi := a[1].sub; }
fn tiefr(i: int64): I { var a: [2]O; a[1].sub.v := i; var t: I := a[1].sub; return t; }
// Aggregatfelder, die als WERT hinausgehen.
fn sub_lok(i: int64): I { var o: O; o.sub.v := i; var s: I := o.sub; o.sub.v := 0; return s; }
fn sub_ret(i: int64): I { var o: O; o.sub.v := i; return o.sub; }
fn sub_elem(i: int64): I { var a: [2]O; a[1].sub.v := i; var s: I := a[1].sub; return s; }
fn ganz(i: int64): O { var o: O; o.sub.v := i; var p: O; p := o; o.sub.v := 0; return p; }
// Das Aggregatfeld als ADRESSE hinaus: der Block muss stehen bleiben.
fn adr_elem(i: int64): int64 { var a: [2]O; a[1].sub.v := i; return a[1].sub as int64; }
fn muell2() { var a: [2]O; a[1].sub.v := 0 - 7; soll(a[1].sub.v, 0 - 7); }
fn umbiegen(i: int64): int64 { var z: P; z.x := 1; gp.x := i; z := gp as P; return z.x; }
fn main(): int64 {
  var h: H := new H();
  var i: int64 := 1;
  while (i < 300) {
    var p: P := elem(i); var m: M := melem(i + 2);
    soll(arg(i + 4), i + 4);
    var d: P := dur(i + 5);
    kla(h, i + 6);
    var mm: M := margm(i + 9);
    muell(i);
    soll(p.x, i); soll(p.w, i + 1); soll(m.x, i + 2); soll(gp.x, i + 4); soll(ga[1].x, i + 4);
    soll(d.x, i + 5); soll(h.p.x, i + 6); soll(mm.x, i + 9);
    soll(zuw(i), i);
    soll(kop(i), i * 1000000 + (i + 3) * 1000 + (i + 3));
    soll(meth(i), i * 1000000 + (i + 1) * 1000 + i);
    muell(i); soll(gm.x, i);
    soll(tief(i), i); tiefg(i + 7); var t: I := tiefr(i + 8); muell(i); soll(gi.v, i + 7); soll(t.v, i + 8);
    var s1: I := sub_lok(i + 10); var s2: I := sub_ret(i + 11); var s3: I := sub_elem(i + 12); var o1: O := ganz(i + 13);
    soll(umbiegen(i + 14), i + 14); muell(i);
    soll(s1.v, i + 10); soll(s2.v, i + 11); soll(s3.v, i + 12); soll(o1.sub.v, i + 13); soll(gp.x, i + 14);
    var sa: int64 := sadr(i + 18); muell(i); muell(i); soll((peek64(sa) == i + 18 || peek64(sa + 8) == i + 18) as int64, 1);
    var q2: int64 := adr_elem(i + 16); muell2(); soll(peek64(q2), i + 16);
    if (fehler != 0) { PrintInt(i); return 1; }
    i := i + 1;
  }
  PrintInt(fehler);
  return 0;
}
LYX
fall alias 0
# Nur IR-Ziele: dort liegen Struct-Locals in der Arena. Auf x86 liegen sie im Rahmen,
# die Adresse waere nach der Rueckkehr ohnehin tot.
quelle adr m.lyx <<'LYX'
type I = struct { v: int64; u: int64; };
type O = struct { sub: I; k: int64; };
type A = struct { f: [8]int64; k: int64; };
fn adr_lok(i: int64): int64 { var o: O; o.sub.v := i; return o.sub as int64; }
fn adr_feld(i: int64): int64 { var o: A; o.f[0] := i; return o.f as int64; }
fn muell() { var o: O; o.sub.v := 0 - 7; var q: A; q.f[0] := 0 - 7; }
fn main(): int64 {
  var i: int64 := 1; var bad: int64 := 0;
  while (i < 300) {
    var p: int64 := adr_lok(i); var q: int64 := adr_feld(i + 1); muell();
    if (peek64(p) != i || peek64(q) != i + 1) { bad := bad + 1; }
    i := i + 1;
  }
  PrintInt(bad); return 0;
}
LYX
fall adr 0 "arm64 riscv64"
ende
