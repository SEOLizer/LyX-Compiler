#!/usr/bin/env bash
# tests/literal_2d_4061_test.sh -- #4061: Literal fuer [N][M]T liegt flach wie das Array selbst.
# Gemessen wird der WERT (x86-64, arm64, riscv64), bei Structs auch die Unabhaengigkeit der Kopie.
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
    "$LYXC" "$TMP/$1.lyx" --std-path="$ROOT" -I "$TMP" $t -o "$TMP/p.bin" >"$TMP/c.log" 2>&1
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

cat > "$TMP/werte.lyx" <<'E'
type S = struct { x: int64; };
var a: [2][3]int64 := [[1,2,3],[4,5,6]];
var g8: [2][2]int8 := [[1,-2],[3,200]];
var gf: [2][2]f64 := [[1.5,2.5],[3.5,4.5]];
con C: [2][2]int64 := [[7,8],[9,10]];
fn main(): int64 {
  var b: [2][3]int64 := [[1,2,3],[4,5,6]];
  PrintInt(a[0][0]); PrintInt(a[0][2]); PrintInt(a[1][0]); PrintInt(a[1][2]); PrintInt(len(a)); PrintStr(" ");
  PrintInt(b[0][0]); PrintInt(b[0][2]); PrintInt(b[1][0]); PrintInt(b[1][2]); PrintInt(len(b)); PrintStr(" ");
  PrintInt(g8[0][1]); PrintStr(","); PrintInt(g8[1][1]); PrintStr(" ");
  var h8: [2][2]int8 := [[1,-2],[3,100]]; PrintInt(h8[0][1]); PrintInt(h8[1][1]); PrintStr(" ");
  PrintInt((gf[0][1]*10.0) as int64); PrintInt((gf[1][0]*10.0) as int64); PrintStr(" ");
  var f: [2][2]f32 := [[1.5,2.5],[3.5,4.5]]; PrintInt((f[1][1]*10.0) as int64); PrintStr(" ");
  PrintInt(C[1][0]); PrintInt(C[0][1]); PrintStr(" ");
  b := [[6,5,4],[3,2,1]]; PrintInt(b[0][0]); PrintInt(b[1][2]); PrintStr(" ");
  var x: int64 := 4; var v: [2][2]int64 := [[x, x+1],[x+2, x+3]]; PrintInt(v[1][1]); PrintInt(v[0][1]); PrintStr("\n");
  return 0; }
E
pruef werte "13462 13462 -2,-56 -2100 2535 45 98 61 75"
cat > "$TMP/structs.lyx" <<'E'
type S = struct { x: int64; y: int64; };
var gp: S;
var gb: [2][2]S := [[gp,gp],[gp,gp]];
var gn: [2][2]int64 := [[gp.x+1,2],[3,gp.x+4]];
fn main(): int64 {
  var p: S; p.x := 1; p.y := 2; var q: S; q.x := 3; q.y := 4;
  var b: [2][2]S := [[p,q],[q,p]]; p.x := 9;
  PrintInt(b[0][0].x); PrintInt(b[0][1].y); PrintInt(b[1][0].x); PrintInt(b[1][1].y); PrintStr(" ");
  b[0][0] := q; PrintInt(b[0][0].x); PrintInt(b[1][1].x); PrintStr(" ");
  gb[0][1].x := 5; PrintInt(gb[0][0].x); PrintInt(gb[0][1].x); PrintInt(gp.x); PrintStr(" ");
  PrintInt(gn[0][0]); PrintInt(gn[1][1]); PrintStr("\n"); return 0; }
E
pruef structs "1432 31 050 14"
cat > "$TMP/mat.lyx" <<'E'
pub var um: [2][3]int64 := [[1,2,3],[4,5,6]];
pub fn ulok(): int64 { var l: [2][2]f64 := [[1,2],[3,4]]; return (l[1][0] * 10.0) as int64; }
E
cat > "$TMP/unit.lyx" <<'E'
import mat;
fn main(): int64 { PrintInt(um[1][2]); PrintInt(um[0][0]); PrintStr(" "); PrintInt(ulok()); PrintStr("\n"); return 0; }
E
pruef unit "61 30"
cat > "$TMP/andere.lyx" <<'E'
fn main(): int64 { var b: [2][3]int64 := [[1,2,3],[4,5,6]]; PrintInt(b[1][0]); PrintStr(" "); var p: [2][2]pchar := [["a","b"],["c","d"]]; PrintStr(p[1][0]); PrintStr(p[0][1]); PrintStr(" "); var d: int64[][] := [[1,2,3],[4]]; PrintInt(len(d)); PrintInt(len(d[0])); PrintStr("\n"); return 0; }
E
pruef andere "4 cb 23"
cat > "$TMP/alias.lyx" <<'E'
type M = [2][2]int64;
fn main(): int64 { var a: M := [[1,2],[3,4]]; PrintInt(a[0][1]); PrintInt(a[1][0]); PrintStr("\n"); return 0; }
E
pruef alias "23"
cat > "$TMP/param.lyx" <<'E'
fn f(p: [2][2]int64): int64 { return p[0][1]*10+p[1][0]; }
fn main(): int64 { PrintInt(f([[1,2],[3,4]])); PrintStr("\n"); return 0; }
E
pruef param "23"
cat > "$TMP/rueck.lyx" <<'E'
fn f(): [2][2]int64 { return [[1,2],[3,4]]; }
fn main(): int64 { var a: [2][2]int64 := f(); PrintInt(a[0][1]); PrintInt(a[1][0]); PrintStr("\n"); return 0; }
E
pruef rueck "23"
cat > "$TMP/methode.lyx" <<'E'
type K = class { fn m(p: [2][2]int64): int64 { return p[0][1]*10+p[1][0]; } };
fn main(): int64 { var k: K := new K(); PrintInt(k.m([[1,2],[3,4]])); PrintStr("\n"); return 0; }
E
pruef methode "23"
cat > "$TMP/platt.lyx" <<'E'
fn main(): int64 { var a: [2][2]int64 := [1,2,3,4]; PrintInt(a[0][1]); PrintInt(a[1][0]); PrintStr("\n"); return 0; }
E
pruef platt "23"
cat > "$TMP/zeile.lyx" <<'E'
fn main(): int64 { var a: [2][2]int64 := [[1,2],[3]]; return 0; }
E
nein zeile "#4061"
cat > "$TMP/namen.lyx" <<'E'
fn main(): int64 { var r: [2]int64 := [1,2]; var a: [2][2]int64 := [r, r]; return 0; }
E
nein namen "#4061"
cat > "$TMP/lang.lyx" <<'E'
var a: [2][2]int64 := [[1,2,3],[3,4]];
fn main(): int64 { return 0; }
E
nein lang "#4061"
exit $FAIL
