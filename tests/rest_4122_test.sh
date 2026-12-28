#!/usr/bin/env bash
# tests/rest_4122_test.sh — #4122, sieben Punkte. Gemessen wird Wert bzw.
# Spitzenspeicher auf x86_64, arm64 und riscv64.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt — NICHT gemessen"; exit 1; fi

# $1 Ziel, $2 Quelle -> Erzeugnis $TMP/bin
bau() {
  local opt=""; [ "$1" = x86 ] || opt="--target=$1"
  rm -f "$TMP/bin"
  (cd "$ROOT" && timeout 120 "$LYXC" "$2" $opt -I "$TMP" -o "$TMP/bin") >"$TMP/bau.log" 2>&1
  [ -f "$TMP/bin" ]
}
lauf() {   # $1 Ziel
  local r=""; [ "$1" = arm64 ] && r="$QEMU_ARM64"; [ "$1" = riscv64 ] && r="$QEMU_RISCV64"
  (ulimit -v 4000000; timeout 60 $r "$TMP/bin" 2>&1)
}
# $1 Name, $2 Erwartung (Zeilen mit Leerzeichen verbunden), Quelle von stdin
wert() {
  cat > "$TMP/p.lyx"
  local t aus
  for t in x86 arm64 riscv64; do
    if ! bau "$t" "$TMP/p.lyx"; then nok "$1 [$t] uebersetzt nicht: $(grep -m1 -i error "$TMP/bau.log")"; continue; fi
    aus="$(lauf "$t" | grep -v Canar | tr '\n' ' ')"; aus="${aus% }"
    if [ "$aus" = "$2" ]; then ok "$1 [$t]"; else nok "$1 [$t] erwartet '$2', war '$aus'"; fi
  done
}
# $1 Name, $2 Ziel, $3 Grenze in KiB, Quelle von stdin
speicher() {
  cat > "$TMP/m.lyx"
  if ! bau "$2" "$TMP/m.lyx"; then nok "$1 [$2] uebersetzt nicht"; return; fi
  local r=""; [ "$2" = arm64 ] && r="$QEMU_ARM64"; [ "$2" = riscv64 ] && r="$QEMU_RISCV64"
  local kb
  kb="$( (ulimit -v 4000000; /usr/bin/time -f '%M' timeout 60 $r "$TMP/bin" >/dev/null) 2>&1 | tail -1)"
  if [ "$kb" -lt "$3" ] 2>/dev/null; then ok "$1 [$2] ${kb} KiB"; else nok "$1 [$2] ${kb} KiB, Grenze $3"; fi
}

# 1: `@a[i]` an eine Funktion (vorher 799 MB auf x86)
speicher "1 @a[i] gibt frei" x86 40000 <<'LYX'
fn f(p: ^int64): int64 { return p^; }
fn h(i: int64): int64 { var a: [500]int64; a[1] := i; return f(@a[1]); }
fn main(): int64 { var i: int64 := 0; var r: int64 := 0; while (i < 200000) { r := r + h(i); i := i + 1; } PrintLn(r); return 0; }
LYX
# 1: behaelt der Gerufene die Adresse, bleibt der Block
wert "1 behaltene Adresse bleibt gueltig" "5" <<'LYX'
var g: int64;
fn halt(p: int64) { g := p; }
fn e() { var a: [500]int64; a[1] := 5; halt(@a[1]); }
fn n(): int64 { var a: [500]int64; a[1] := 9; return a[1]; }
fn main(): int64 { e(); var k: int64 := n(); PrintLn(peek64(g)); return 0; }
LYX

# 2: `[N]T`-Lambdaparameter
wert "2 Lambdaparameter [N]T" "12 34 7" <<'LYX'
fn main(): int64 {
  var f := fn(a: [2]int64): int64 { return a[0]*10 + a[1]; };
  var g := fn(a: [2][2]int64): int64 { return a[1][0]*10 + a[1][1]; };
  var w := fn(a: [2]int64) { a[0] := 7; };
  var x: [2]int64 := [1,2]; var y: [2][2]int64 := [[1,2],[3,4]];
  PrintLn(f(x)); PrintLn(g(y)); w(x); PrintLn(x[0]); return 0; }
LYX

# 3: Bereichstyp als Element und ueber Alias. Laufzeit: Abbruch; Konstante: Meldung.
for f in "Index:var a: [2]R; a[0] := v();" "Alias:var q: Q2 := v();" "Literal:var a: [2]R := [1, v()];" \
         "push:var d: R[] := []; push(d, v());" "Methode_push:var d: R[] := []; d.push(v());" \
         "Feld:var h := new H(); h.a[0] := v();" "Methode_self:var h: H := new H(); h.S();" \
         "Methode_push_self:var h: H := new H(); h.d := []; h.T();" "Kette:var o: G := new G(); o.h := new H(); o.h.a[0] := v();" \
         "Aufruf:var h := mkH(); h.a[0] := v();" "Global:g[1] := v();" "Verbund:var a: [2]R; a[0] := 8; a[0] += 5;"; do
  printf 'type R = int64 range 0..10;\ntype Q = R;\ntype Q2 = Q;\ntype H = class { a: [2]R; d: R[]; fn S() { self.a[0] := v(); } fn T() { self.d.push(v()); } };\ntype G = class { h: H; };\nvar g: [2]R;\nfn v(): int64 { return 50; }\nfn mkH(): H { var h := new H(); return h; }\nfn main(): int64 { %s PrintLn("DURCH"c); return 0; }\n' "${f#*:}" > "$TMP/p.lyx"
  for t in x86 arm64 riscv64; do
    if ! bau "$t" "$TMP/p.lyx"; then nok "3 ${f%%:*} [$t] uebersetzt nicht"; continue; fi
    aus="$(lauf "$t")"; rc=$?
    case "$aus" in *DURCH*) nok "3 ${f%%:*} [$t] nimmt 50 an" ;;
      *Bereichstyp*) ok "3 ${f%%:*} [$t] rc=$rc" ;; *) nok "3 ${f%%:*} [$t] rc=$rc '$aus'" ;; esac
  done
done
for f in "a[0] := 50;" "var b: [2]R := [1, 50];"; do
  printf 'type R = int64 range 0..10;\nfn main(): int64 { var a: [2]R; %s return 0; }\n' "$f" > "$TMP/p.lyx"
  if ! bau x86 "$TMP/p.lyx" && grep -q 'ausserhalb des Bereichs' "$TMP/bau.log"; then ok "3 Konstante abgewiesen: $f"; else nok "3 Konstante angenommen: $f"; fi
done
cat > "$TMP/rg_u.lyx" <<'LYX'
unit rg_u;
pub type R = int64 range 0..10;
LYX
printf 'import rg_u;\ntype Z = R;\nfn v(): int64 { return 50; }\nfn main(): int64 { var q: Z := v(); PrintLn("DURCH"c); return 0; }\n' > "$TMP/p.lyx"
for t in x86 arm64 riscv64; do
  if bau "$t" "$TMP/p.lyx" && ! lauf "$t" | grep DURCH >/dev/null; then ok "3 Alias auf importierten Bereich [$t]"; else nok "3 Alias auf importierten Bereich [$t]"; fi
done
wert "3 gueltige Werte" "17" <<'LYX'
type R = int64 range 0..10;
type Q = R;
fn main(): int64 { var a: [2]Q; a[0] := 7; var d: R[] := [2,3]; d.push(a[0]); PrintLn(a[0]+d[2]+d[1]); return 0; }
LYX

# 4: methodenlose Klasse `x[0] := k` kopiert auf allen Zielen
wert "4 x[0] := k kopiert" "1 2 1 2" <<'LYX'
type K = class { v: int64; w: int64; };
fn main(): int64 { var k := new K(); k.v := 1; k.w := 2;
  var x: [2]K; x[0] := k; var d: K[] := new K[1]; d[0] := k; k.v := 9; k.w := 9;
  PrintLn(x[0].v); PrintLn(x[0].w); PrintLn(d[0].v); PrintLn(d[0].w); return 0; }
LYX

# 5: `var q := o.p; q.x`
wert "5 var q := o.p" "5 6 9 7 11 3 5" <<'LYX'
type P = class { x: int64; fn G(): int64 { return self.x + 1; } };
type M = class { y: int64; z: int64; };
type S = struct { a: int64; };
type O = class { p: P; m: M; s: S; };
fn mk(): O { var o := new O(); o.p := new P(); o.p.x := 5; o.m := new M(); o.m.y := 7; o.s.a := 3; return o; }
var g: O;
fn main(): int64 {
  var o: O := mk();
  var q := o.p; PrintLn(q.x); PrintLn(q.G()); q.x := 9; PrintLn(o.p.x);
  var r := o.m; PrintLn(r.y); r.y := 11; PrintLn(o.m.y);
  var s := o.s; PrintLn(s.a);
  g := mk(); var q2 := g.p; PrintLn(q2.x);
  return 0; }
LYX

wert "5 var q := o.p ohne Typ an o" "7 7 4" <<'LYX'
type P = class { x: int64; };
type O = class { p: P; };
fn mk(): O { var o := new O(); o.p := new P(); o.p.x := 4; return o; }
fn main(): int64 { var o := new O(); o.p := new P(); o.p.x := 7; var q := o.p; PrintLn(q.x); var w: P := o.p; PrintLn(w.x);
  var m := mk(); var r := m.p; PrintLn(r.x); return 0; }
LYX

# 6: ungesetztes `pchar`-Feld ist leer
wert "6 ungesetztes pchar-Feld" "0 | a a a 0 0 hihi" <<'LYX'
type K = class { s: pchar; n: int64; };
var g: pchar;
fn main(): int64 { var k := new K();
  PrintLn(StrLen(k.s)); PrintStr(k.s); PrintLn("|"c);
  PrintLn(StrConcat(k.s, "a"c)); PrintLn(StrConcat("a"c, k.s)); PrintLn(k.s + "a"c);
  var c: pchar := StrCopy(k.s); PrintLn(StrLen(c)); PrintLn(StrLen(g));
  k.s := "hi"c; PrintLn(k.s + k.s); return 0; }
LYX

# 7: `[N]S`-Literal in der Schleife (vorher +60 MB je 300000 Durchlaeufe)
for t in arm64 riscv64; do
  speicher "7 [N]S-Literal in Schleife" $t 40000 <<'LYX'
type S = struct { a: int64; b: int64; };
fn main(): int64 { var r: int64 := 0; var i: int64 := 0;
  while (i < 600000) { var a: [4]S := [S{a:i,b:1}, S{a:2,b:3}, S{a:4,b:5}, S{a:6,b:7}]; r := r + a[0].a + a[3].b; i := i + 1; }
  PrintLn(r); return 0; }
LYX
done
wert "7 Werte, break/continue/return" "20 1008" <<'LYX'
type S = struct { a: int64; b: int64; };
fn mk(x: int64): S { var s: S; s.a := x; return s; }
fn h(): int64 { var j: int64 := 0; var r: int64 := 0;
  while (j < 4) { j := j + 1; var a: [2]S := [S{a:j}, S{a:10}];
    if (j == 2) { continue; } if (j == 4) { break; } r := r + a[0].a + a[1].a; }
  return r - 4; }
fn i(): int64 { var s: S := S{a:5,b:6}; var a: [3]S := [s, mk(1000), S{b:2}]; a[0].a := a[0].a + 1; return a[0].a + a[1].a + a[2].b; }
fn main(): int64 { PrintLn(h()); PrintLn(i()); return 0; }
LYX

# 5: Klasse aus importierter Unit, auch ueber untypisiertes Local und Aufruf
cat > "$TMP/kl_u.lyx" <<'LYX'
unit kl_u;
pub type P = class { x: int64; };
pub type S = struct { a: int64; };
pub type O = class { p: P; s: S; };
pub fn mk(): O { var o := new O(); o.p := new P(); o.p.x := 4; o.s.a := 2; return o; }
LYX
wert "5 var q := o.p bei importierter Klasse" "4 2 4 3 4 4" <<'LYX'
import kl_u;
type L = class { o: O; };
fn main(): int64 {
  var o: O := mk(); var q := o.p; PrintLn(q.x); var s := o.s; PrintLn(s.a);
  var m := mk(); var r := m.p; PrintLn(r.x);
  var n := new O(); n.p := new P(); n.p.x := 3; var t := n.p; PrintLn(t.x);
  var l := new L(); l.o := mk(); var u := l.o.p; PrintLn(u.x); var w := mk().p; PrintLn(w.x); return 0; }
LYX

# 7: weniger Elemente als N, Aggregatfelder, Kopie `var z := a[i]`, `dispose`
for t in arm64 riscv64; do
  speicher "7 weniger Elemente als N" $t 30000 <<'LYX'
type S = struct { a: int64; b: int64; };
fn h(i: int64): int64 { var a: [4]S := [S{a:i,b:1}]; return a[0].a + a[0].b; }
fn main(): int64 { var i: int64 := 0; var r: int64 := 0; while (i < 600000) { r := r + h(i); i := i + 1; } PrintLn(r); return 0; }
LYX
  speicher "7 S mit Aggregat- und pchar-Feldern" $t 30000 <<'LYX'
type I = struct { u: int64; v: int64; };
type T = struct { a: int64; inner: I; name: pchar; f: [3]int64; };
fn h(i: int64): int64 { var a: [2]T := [T{a:i}, T{a:2}]; a[0].inner.u := 3; a[0].f[1] := 4; a[0].name := "xy"c;
  return a[0].a + a[0].inner.u + a[0].f[1] + StrLen(a[0].name) + a[1].a; }
fn main(): int64 { var i: int64 := 0; var r: int64 := 0; while (i < 400000) { r := r + h(i); i := i + 1; } PrintLn(r); return 0; }
LYX
done
# Gegenseite: was aus dem Array herauskommt, ueberlebt die Freigabe
wert "7 entkommene Werte bleiben gueltig" "6 42 7 0" <<'LYX'
type I = struct { u: int64; v: int64; };
type S = struct { a: int64; b: int64; };
type T = struct { a: int64; inner: I; };
var gs: S;
var gi: I;
fn ret(): S { var a: [2]S := [S{a:5}, S{a:6}]; return a[1]; }
fn agg() { var a: [1]T := [T{a:1}]; a[0].inner.u := 42; gi := a[0].inner; }
fn behalte(s: S) { gs := s; }
fn arg() { var a: [1]S := [S{a:7}]; behalte(a[0]); }
fn muell(): int64 { var a: [2]S := [S{a:90}, S{a:91}]; var b: [1]T := [T{a:92}]; return a[0].a + b[0].a; }
fn disp(): int64 { var k: int64 := 0; while (k < 3) { k := k + 1; var a: [2]S := [S{a:k}, S{a:2}]; dispose a; }
  var b: [2]S := [S{a:1}, S{a:2}]; var d: [2]S := [S{a:3}, S{a:4}]; return b[1].a + d[0].a - 5 + b[0].a - 1; }
fn main(): int64 { var r: S := ret(); agg(); arg(); var x: int64 := muell();
  PrintLn(r.a); PrintLn(gi.u); PrintLn(gs.a); PrintLn(disp()); return 0; }
LYX

# 7: Kopien aus einem freigegebenen Array, Plaetze hinter dem Literal, importiertes Struct
wert "7 var z := a[i] ist eine Kopie" "6 8 10" <<'LYX'
type S = struct { a: int64; b: int64; };
var gs: S;
fn f(): S { var a: [2]S := [S{a:5},S{a:6}]; var z := a[1]; return z; }
fn f2() { var a: [2]S := [S{a:7},S{a:8}]; var z := a[1]; gs := z; }
fn f3(): S { var a: [2]S := [S{a:9},S{a:10}]; var z: S := a[1]; return z; }
fn muell(): int64 { var a: [2]S := [S{a:90}, S{a:91}]; var b: [2]S := [S{a:92}, S{a:93}]; return a[0].a + b[0].a; }
fn main(): int64 { var r: S := f(); var x: int64 := muell(); PrintLn(r.a); f2(); x := muell(); PrintLn(gs.a);
  var t: S := f3(); x := muell(); PrintLn(t.a); return 0; }
LYX
wert "7 Plaetze hinter dem Literal" "3021" <<'LYX'
type S = struct { a: int64; b: int64; };
fn h(): int64 { var k: int64 := 0; var r: int64 := 0; while (k < 3) { k := k + 1;
  var b: [2]S := [S{a:100}, S{a:200}]; var a: [4]S := [S{a:1}]; var c: [2]S := [S{a:300}, S{a:400}];
  a[3].a := 7; r := r + a[3].a + b[0].a + b[1].a + c[0].a + c[1].a; } return r; }
fn main(): int64 { PrintLn(h()); return 0; }
LYX
cat > "$TMP/st_imp.lyx" <<'LYX'
unit st_imp;
pub type I = struct { u: int64; v: int64; };
pub type S = struct { a: int64; b: int64; inner: I; };
LYX
wert "7 Struct aus importierter Unit" "5 6 7 3 4" <<'LYX'
import st_imp;
fn h() { var a: [2]S := [S{a:5,b:6}, S{a:7}]; var c: [2]S := [S{a:1, inner: I{u:2,v:3}}, S{a:4}];
  PrintLn(a[0].a); PrintLn(a[0].b); PrintLn(a[1].a); PrintLn(c[0].inner.v); PrintLn(c[1].a); }
fn main(): int64 { h(); return 0; }
LYX

echo "rest_4122: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
