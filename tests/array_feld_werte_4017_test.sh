#!/usr/bin/env bash
# tests/array_feld_werte_4017_test.sh -- #4017: Array-Felder und Array-Literale.
# Gemessen wird der WERT (x86-64, arm64, riscv64) und bei Schleifen der Speicher.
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

# Literal als Argument: zwischen anderen Argumenten, in einer Schleife, im Konstruktor, abgelegt.
cat > "$TMP/arg.lyx" <<'E'
type S = class { h: array<int64>; pub fn Create(a: array<int64>) { self.h := a; } };
fn g(a: int64, b: array<int64>, c: int64): int64 { return a*100 + b[0]*10 + c; }
fn main(): int64 {
  var x: int64 := 5; PrintInt(g(1, [2,3], 4)); PrintStr(" "); PrintInt(g(x, [x+1], x+2)); PrintStr(" ");
  var t: int64 := 0; var i: int64 := 0; while (i < 300000) { t += g(0, [1,2,3], 0); i += 1; } PrintInt(t); PrintStr(" ");
  var s: S := new S([1,-2]); s.h := [3]; PrintInt(len(s.h)*100 + s.h[0]); PrintStr(" ");
  var u: int64 := 0; i := 0; while (i < 300000) { var v: S := new S([i]); u += v.h[0]; dispose v; i += 1; } PrintInt(u);
  return 0; }
E
pruef arg "124 567 3000000 103 44999850000"

# push auf ein geerbtes Array-Feld; Basis ohne Methoden, Ableitung mit Methoden.
cat > "$TMP/erbe.lyx" <<'E'
type A = class { z: int64; a: array<int64>; };
type B = class extends A { y: int64; };
type C = class extends B { n: int64; pub fn add(v: int64) { push(self.a, v); self.a.push(v+1); self.z := self.z + 1; } };
fn rd(a: A): int64 { return len(a.a)*100 + a.z; }
fn main(): int64 { var c: C := new C(); c.n := 7; c.add(5); c.add(6); var a: A := new A(); a.z := 3;
  PrintInt(rd(c)); PrintStr(" "); PrintInt(rd(a)); PrintStr(" "); PrintInt(c.a[1]*10 + c.n); return 0; }
E
pruef erbe "402 3 67"

# Wertkopie fester Arrays: Literal/Variable/Feld an Feld, Feld/Zeile an Variable.
cat > "$TMP/kopie.lyx" <<'E'
type S = struct { a: int64; e: [4]int64; m: [2][3]int64; s: [4]int8; f: [2]f64; };
type K = class { e: int64[3]; pub fn set(x: int64) { self.e := [x, x+1, x+2]; } };
fn main(): int64 {
  var s: S; s.e := [1,-2,3,-4]; PrintInt(s.e[0]*1000+s.e[1]*100+s.e[2]*10+s.e[3]); PrintStr(" ");
  s.s := [-1,2,-3,4]; PrintInt(s.s[0]*1000+s.s[2]*10+s.s[3]); PrintStr(" ");
  s.f := [1.5, 2.0]; var g: f64[2] := s.f; PrintInt((g[0]*10.0) as int64 + (g[1] as int64)); PrintStr(" ");
  var two: [2][3]int64; two[1][0] := 4; two[1][1] := 5; two[1][2] := 6; var row: [3]int64 := two[1]; two[1][0] := 0;
  PrintInt(row[0]*100+row[1]*10+row[2]); PrintStr(" "); row := two[1]; PrintInt(row[0]*100+row[1]*10+row[2]); PrintStr(" ");
  var k: K := new K(); k.set(3); PrintInt(k.e[0]*100+k.e[1]*10+k.e[2]); PrintStr(" ");
  var arr: [2]S; arr[1].e[2] := 7; var q: int64[4] := arr[1].e; q[2] := 5; PrintInt(arr[1].e[2]*10+q[2]); PrintStr(" ");
  var t: S; t.e[1] := 5; s.e := t.e; t.e[1] := 0; PrintInt(s.e[1]);
  return 0; }
E
pruef kopie "826 -1026 17 456 56 345 75 5"

# [N]Struct-Felder in Array-Elementen und inline liegenden Structs haben Objekte.
cat > "$TMP/slots.lyx" <<'E'
type Y = struct { v: int64; };
type A = struct { ys: [2]Y; };
type O = struct { a: A; n: int64; };
type H = class { arr: [2]A; };
fn main(): int64 {
  var o: O; o.a.ys[1].v := 2; var d: A[] := new A[3]; d[2].ys[1].v := 3;
  var arr: [2]A; arr[1].ys[0].v := 4; var h: H := new H(); h.arr[1].ys[1].v := 5;
  PrintInt(o.a.ys[1].v*1000 + d[2].ys[1].v*100 + arr[1].ys[0].v*10 + h.arr[1].ys[1].v); return 0; }
E
pruef slots "2345"

# pop(..).feld und int64[][].
cat > "$TMP/pop.lyx" <<'E'
type P = struct { x: int64; y: int64; };
type H = class { ps: array<P>; g: int64[][]; };
fn sum(g: int64[][]): int64 { var t: int64 := 0; var i: int64 := 0; while (i < len(g)) { var j: int64 := 0; while (j < len(g[i])) { t := t + g[i][j]; j += 1; } i += 1; } return t; }
fn main(): int64 {
  var arr: array<P>; var p: P; p.x := 3; p.y := 4; push(arr, p); p.y := 5; push(arr, p); push(arr, p);
  var h: H := new H(); push(h.ps, p); var a: int64 := pop(arr).y; var b: int64 := arr.pop().x; var c: int64 := pop(h.ps).y;
  PrintInt(a*100+b*10+c); PrintStr(" ");
  var g: int64[][]; var r: int64[]; push(r, 1); push(r, 9); push(g, r); push(h.g, r); h.g[0][1] := 7;
  var z: int64[] := g[0]; PrintInt(sum(g)*1000 + h.g[0][1]*100 + len(h.g[0])*10 + z[0]); return 0; }
E
pruef pop "535 8721"

printf 'type S = struct { e: [4]int64; };\nfn main(): int64 { var s: S; s.e := [1,2]; return 0; }\n' > "$TMP/lang.lyx"
nein lang "andere Elementzahl"
printf 'type S = struct { e: [2]int64; };\nfn main(): int64 { var s: S; s.e := [s.e[1], s.e[0]]; return 0; }\n' > "$TMP/tausch.lyx"
nein tausch "liest aus dem Ziel"
printf 'type S = struct { m: [2][2]int64; };\nfn main(): int64 { var s: S; var t: S; s.m := t.m; return 0; }\n' > "$TMP/zwei.lyx"
nein zwei "laesst sich nicht kopieren"

exit $FAIL
