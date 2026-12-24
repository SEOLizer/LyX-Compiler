#!/usr/bin/env bash
# tests/feld_struct_kopie_4040_test.sh -- #4040: die Wertkopie eines Structs mit
# `[N]Struct`-Feldern kopiert die Elemente, nicht deren Zeiger (x86-64 wie arm64/riscv64).
# Gemessen wird der WERT der QUELLE nach Aendern der Kopie. Dazu `T[][]` jeder
# Elementart samt push/pop auf g[i] und der f64-Typ von pop().
set -uo pipefail
ulimit -c 0
ulimit -s 8192
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0

# pruef <name> <erwartete Ausgabe> -- Quelle in $TMP/<name>.lyx
pruef() {
  local z t run got mb
  for z in linux arm64 riscv64; do
    [ "$z" = arm64 ] && [ -z "$QEMU_ARM64" ] && { echo "HINWEIS: kein qemu-aarch64"; continue; }
    [ "$z" = riscv64 ] && [ -z "$QEMU_RISCV64" ] && { echo "HINWEIS: kein qemu-riscv64"; continue; }
    t=""; [ "$z" = linux ] || t="--target=$z"
    rm -f "$TMP/p.bin"
    "$LYXC" "$TMP/$1.lyx" --std-path="$ROOT" $t -o "$TMP/p.bin" >"$TMP/c.log" 2>&1
    [ -f "$TMP/p.bin" ] || { echo "FAIL $1 ($z) uebersetzt nicht: $(grep -m2 -i 'error\|lyxc:' "$TMP/c.log")"; FAIL=1; continue; }
    run=""; [ "$z" = arm64 ] && run="$QEMU_ARM64"; [ "$z" = riscv64 ] && run="$QEMU_RISCV64"
    got="$(/usr/bin/time -o "$TMP/rss" -f '%M' timeout 60 $run "$TMP/p.bin" 2>&1)"
    mb=$(( $(tail -1 "$TMP/rss") / 1024 ))
    if [ "$got" != "$2" ]; then echo "FAIL $1 ($z): '$got' statt '$2'"; FAIL=1
    elif [ "$mb" -gt 500 ]; then echo "FAIL $1 ($z): $mb MB"; FAIL=1
    else echo "PASS $1 ($z)"; fi
  done
}
# nein <name> <Teil der Meldung>
nein() {
  if "$LYXC" "$TMP/$1.lyx" --std-path="$ROOT" -o "$TMP/n.bin" >"$TMP/c.log" 2>&1; then echo "FAIL $1 angenommen"; FAIL=1
  elif grep -q "$2" "$TMP/c.log"; then echo "PASS $1 abgewiesen"
  else echo "FAIL $1: $(grep -m1 error "$TMP/c.log")"; FAIL=1; fi
}

cat > "$TMP/wege.lyx" <<'E'
type Y = struct { v: int64; };
type A = struct { ys: [2]Y; n: int64; };
type M = struct { ys: [2]Y; pub fn get(): int64 { return self.ys[1].v; } };
type N = struct { a: A; z: int64; };
type H = class { a: A; };
fn val(a: A): int64 { a.ys[1].v := 50; return a.ys[1].v; }
fn ret(a: A): A { return a; }
fn main(): int64 {
  var a: A; a.ys[1].v := 1;
  var p: A := a; p.ys[1].v := 3; PrintInt(a.ys[1].v); PrintStr(" ");
  var q: A; q := a; q.ys[1].v := 4; PrintInt(a.ys[1].v); PrintStr(" ");
  PrintInt(val(a)); PrintInt(a.ys[1].v); PrintStr(" ");
  var r: A := ret(a); r.ys[1].v := 5; PrintInt(a.ys[1].v); PrintStr(" ");
  var m: M; m.ys[1].v := 1; var m2: M := m; m2.ys[1].v := 3; PrintInt(m.get()); PrintStr(" ");
  var n: N; n.a.ys[1].v := 1; var n2: N := n; n2.a.ys[1].v := 3; PrintInt(n.a.ys[1].v); PrintStr(" ");
  var arr: [2]A; arr[0].ys[1].v := 1; var e: A := arr[0]; e.ys[1].v := 3; PrintInt(arr[0].ys[1].v); PrintStr(" ");
  arr[1] := arr[0]; arr[1].ys[1].v := 6; PrintInt(arr[0].ys[1].v); PrintStr(" ");
  var d: array<A>; push(d, a); d[0].ys[1].v := 7; PrintInt(a.ys[1].v); PrintStr(" ");
  var h: H := new H(); h.a := a; h.a.ys[1].v := 8; PrintInt(a.ys[1].v);
  PrintStr("\n"); return 0; }
E
pruef wege "1 1 501 1 1 1 1 1 1 1"

cat > "$TMP/ziele.lyx" <<'E'
type Y = struct { v: int64; w: int64; };
type Z = struct { zs: [2]Y; };
type A = struct { ys: [2]Y; deep: [2]Z; n: int64; };
type H = class { a: A; many: array<A>; pub fn get(): A { return self.a; } };
var g: A;
var g2: A := g;
fn mk(x: int64): A { var a: A; a.ys[0].v := x; a.ys[1].w := x+1; a.deep[1].zs[1].v := x+2; a.n := x+3; return a; }
fn st(a: A): int64 { return a.ys[0].v*1000 + a.ys[1].w*100 + a.deep[1].zs[1].v*10 + a.n; }
fn zap(a: A) { a.ys[0].v := 0; a.deep[1].zs[1].v := 0; }
fn main(): int64 {
  var a: A := mk(1);
  g := a; g.ys[0].v := 9; g.deep[1].zs[1].v := 9; PrintInt(st(a)); PrintStr(" "); PrintInt(st(g)); PrintStr(" ");
  g2 := a; a.ys[0].v := 5; PrintInt(st(g2)); PrintStr(" "); a.ys[0].v := 1;
  var h: H := new H(); h.a := a; a.deep[1].zs[1].v := 7; PrintInt(st(h.a)); PrintStr(" "); a.deep[1].zs[1].v := 3;
  var r: A; r := h.get(); r.ys[0].v := 8; PrintInt(st(h.a)); PrintStr(" ");
  zap(a); PrintInt(st(a)); PrintStr(" ");
  var d: array<A>; push(d, a); push(d, a); var t: A := pop(d); push(d, mk(2)); PrintInt(st(t)); PrintStr(" ");
  d[0] := mk(4); d[1].ys[0].v := 7; PrintInt(st(d[0])); PrintStr(" "); PrintInt(st(t)); PrintStr(" ");
  var f: [2]A; f[0] := a; f[1] := f[0]; f[1].deep[1].zs[1].v := 8; PrintInt(st(f[0])); PrintStr(" ");
  var m: [2][2]A; m[1][1] := a; a.ys[0].v := 6; PrintInt(st(m[1][1])); PrintStr(" "); a.ys[0].v := 1;
  var l: array<A> := [a, a]; l[0].ys[0].v := 6; PrintInt(st(a)); PrintStr(" "); PrintInt(st(l[1])); PrintStr(" ");
  h.many := [a]; h.many[0] := mk(5); PrintInt(st(h.many[0])); PrintStr(" ");
  var i: int64 := 0; while (i < 300000) { a := a; r := a; a := r; i += 1; } PrintInt(st(a));
  PrintStr("\n"); return 0; }
E
pruef ziele "1234 9294 1234 1234 1234 1234 1234 4567 1234 1234 1234 1234 1234 5678 1234"

cat > "$TMP/teile.lyx" <<'E'
type Y = struct { v: int64; };
type A = struct { ys: [2]Y; };
fn main(): int64 { var a: A; a.ys[0].v := 1; var q: A; q.ys := a.ys; q.ys[0].v := 3; PrintInt(a.ys[0].v);
var z: [2]Y := a.ys; z[0].v := 4; PrintInt(a.ys[0].v); var y: Y; y.v := 7; a.ys[1] := y; y.v := 8; PrintInt(a.ys[1].v); var w: Y := a.ys[1]; w.v := 9; PrintInt(a.ys[1].v); PrintStr("\n"); return 0; }
E
pruef teile "1177"

cat > "$TMP/methoden.lyx" <<'E'
type S = struct { x: int64; pub fn g(): int64 { return self.x; } };
type P = struct { ss: [2]S; };
fn main(): int64 { var u: P; u.ss[0].x := 1; PrintInt(u.ss[0].x); PrintInt(u.ss[0].g()); var w: P := u; w.ss[0].x := 3; PrintInt(u.ss[0].x); var s: S; s.x := 5; u.ss[1] := s; s.x := 6; PrintInt(u.ss[1].x); PrintStr("\n"); return 0; }
E
pruef methoden "1115"

cat > "$TMP/klassen.lyx" <<'E'
type Y = struct { v: int64; };
type K = class { x: int64; };
type S = struct { x: int64; pub fn g(): int64 { return self.x; } };
type A = class { ys: [2]Y; };
type B = class { ys: [2]Y; pub fn g(): int64 { return self.ys[1].v; } };
type P = struct { ks: [2]K; ss: [2]S; };
fn main(): int64 {
  var a: A := new A(); a.ys[1].v := 1; var p: A := a; p.ys[1].v := 3; PrintInt(a.ys[1].v); PrintStr(" ");
  var b: B := new B(); b.ys[1].v := 1; var q: B := b; q.ys[1].v := 3; PrintInt(b.ys[1].v); PrintStr(" ");
  var arr: [2]A; arr[0].ys[1].v := 1; var e: A := arr[0]; e.ys[1].v := 3; PrintInt(arr[0].ys[1].v); PrintStr(" ");
  var u: P; var k: K := new K(); k.x := 1; u.ks[0] := k; u.ss[0].x := 1; var w: P := u; w.ks[0].x := 3; w.ss[0].x := 3; PrintInt(u.ks[0].x*10+u.ss[0].x);
  PrintStr("\n"); return 0; }
E
pruef klassen "3 3 3 31"

# Modulvariablen: auch ihre Slots brauchen Objekte (vorher SIGSEGV auf x86-64).
cat > "$TMP/modul.lyx" <<'E'
type Y = struct { v: int64; };
type A = struct { ys: [2]Y; };
type O = struct { a: A; };
var g: A;
var o: O;
var ga: [2]A;
var gn: [2][2]A;
var g2: A;
fn main(): int64 { g.ys[1].v := 2; o.a.ys[1].v := 3; ga[1].ys[1].v := 4; gn[1][1].ys[0].v := 5;
  PrintInt(g.ys[1].v*1000+o.a.ys[1].v*100+ga[1].ys[1].v*10+gn[1][1].ys[0].v); PrintStr(" "); g2 := g; g.ys[1].v := 7; PrintInt(g2.ys[1].v); return 0; }
E
pruef modul "2345 2"

# Innere Arrays jeder Elementart: Index, push/pop auf g[i], Index nur einmal.
cat > "$TMP/innen.lyx" <<'E'
type H = class { g: int64[][]; };
type S = struct { a: int64; b: int64; };
var calls: int64 := 0;
var gm: int64[][];
fn f(): int64 { calls := calls + 1; return 0; }
fn main(): int64 {
  var g: int64[][]; var r: int64[]; push(r, 1); push(g, r);
  push(g[0], 2); g[0].push(3); var i: int64 := 0; while (i < 2000) { push(g[f()], i); i += 1; }
  PrintInt(len(g[0])); PrintStr(" "); PrintInt(g[0][2002] + g[0][2]*10000); PrintStr(" "); PrintInt(calls); PrintStr(" ");
  var h: H := new H(); var r2: int64[]; push(r2, 1); push(h.g, r2); push(h.g[0], 5); PrintInt(len(h.g[0])*10 + h.g[0][1]); PrintStr(" ");
  PrintInt(pop(g[f()])); PrintStr(" "); PrintInt(g[0].pop()); PrintInt(len(g[0])); PrintStr(" ");
  var r3: int64[]; push(r3, 4); push(gm, r3); push(gm[0], 6); PrintInt(gm[0][1]); PrintStr(" ");
  var fg: f64[][]; var fr: f64[]; push(fr, 0.5); push(fg, fr); push(fg[0], 2.5); var fz: f64 := fg[0][0] + fg[0].pop(); PrintInt((fz*10.0) as int64); PrintStr(" ");
  var sg: S[][]; var sr: S[]; var s: S; s.a := 1; push(sr, s); push(sg, sr); s.a := 2; push(sg[0], s); s.a := 9; PrintInt(sg[0][0].a*100 + sg[0][1].a*10 + len(sg[0])); var t: S := pop(sg[0]); PrintInt(t.a); PrintStr(" ");
  var bg: int8[][]; var br: int8[]; push(br, 1); push(bg, br); push(bg[0], 127); push(bg[0], 0-1); PrintInt(bg[0][1] + bg[0][2]); PrintStr(" ");
  var pg: pchar[][]; var pr: pchar[]; push(pr, "x"c); push(pg, pr); push(pg[0], "yz"c); PrintStr(pg[0][1]); PrintStr(pg[0].pop()); PrintStr(" ");
  var d: int64[][][]; var m: int64[][]; var r4: int64[]; push(r4, 1); push(m, r4); push(d, m); push(d[0][0], 8); PrintInt(d[0][0][1]*10 + len(d[0][0]));
  PrintStr("\n"); return 0; }
E
pruef innen "2003 31999 2000 25 1999 19982001 6 30 1222 126 yzyz 82"

cat > "$TMP/popf.lyx" <<'E'
fn main(): int64 { var fr: f64[]; push(fr, 0.5); push(fr, 2.5); var fz: f64 := fr[0] + fr.pop(); PrintInt((fz*10.0) as int64); push(fr, 2.5); fz := pop(fr) + 1.0; PrintInt((fz*10.0) as int64); return 0; }
E
pruef popf "3035"

cat > "$TMP/rest.lyx" <<'E'
type Y = struct { v: int64; };
type A = struct { ys: [2]Y; };
type H = class { a: A; pub fn get(): A { return self.a; } };
var g: A;
fn gl(): A { return g; }
fn wirf() { var a: A; a.ys[1].v := 4; throw a; }
fn main(): int64 {
  var h: H := new H(); h.a.ys[1].v := 1; var r: A := h.get(); r.ys[1].v := 9; PrintInt(h.a.ys[1].v); r := h.get(); r.ys[1].v := 9; PrintInt(h.a.ys[1].v);
  g.ys[1].v := 2; var s: A := gl(); s.ys[1].v := 9; PrintInt(g.ys[1].v);
  var c: A; var d: A; d.ys[1].v := 5; var zu := fn () { c := d; }; zu(); d.ys[1].v := 6; PrintInt(c.ys[1].v);
  try { wirf(); } catch (e: A) { var f: A := e; f.ys[1].v := 0; PrintInt(e.ys[1].v); }
  return 0; }
E
pruef rest "11254"

# append(g[i], x) wie push; `T[][]` in einer importierten Unit
cat > "$TMP/ap.lyx" <<'E'
fn main(): int64 { var g: f64[][]; var r: f64[]; push(r, 1.5); push(g, r); append(g[0], 2.5); PrintInt(len(g[0])); var s: f64 := 0.0; for v in g[0] { s := s + v; } PrintInt((s*10.0) as int64); return 0; }
E
pruef ap "240"
cat > "$TMP/uu.lyx" <<'E'
unit uu;
pub fn t(): int64 { var g: f64[][]; var r: f64[]; push(r, 1.5); push(g, r); push(g[0], 2.0); return ((g[0][0] + g[0][1]) * 10.0) as int64; }
E
printf 'import uu;\nfn main(): int64 { PrintInt(t()); return 0; }\n' > "$TMP/um.lyx"
( cd "$TMP" && pruef um "35"; exit $FAIL ) || FAIL=1

exit $FAIL
