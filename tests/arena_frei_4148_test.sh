#!/usr/bin/env bash
# tests/arena_frei_4148_test.sh -- #4148: auf den IR-Zielen wuchs jeder Durchlauf
# (Struct-Arrays, Literale, Struct-Ergebnis, Struct-Literal). Geprueft werden BEIDE
# Seiten: die Werte (eine zu fruehe Freigabe ueberschreibt lebende Bloecke) und
# der Spitzenspeicher.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cat > "$TMP/m.lyx" <<'LYX'
import std.io;
type P = struct { x: int64; y: int64; z: int64; w: int64; };
var fehler: int64 := 0;
fn soll(a: int64, b: int64) { if (a != b) { fehler := fehler + 1; } }
fn g(p: P): int64 { return p.x + p.w; }
fn mk(i: int64): P { var p: P; p.x := i; p.w := 1; return p; }
fn elem(i: int64): P { var a: [4]P; a[1].x := i; return a[1]; }
fn rueck(i: int64) { var q: P := elem(i); var r: P := elem(i + 5); soll(q.x, i); soll(r.x, i + 5); }
fn zuw(i: int64) { var z: P; if (i >= 0) { var a: [4]P; a[1].x := i; z := a[1]; a[1].x := 0; } var b: [4]P; b[1].x := i + 7; soll(z.x, i); soll(b[1].x, i + 7); }
fn felder(i: int64) {
  var a: [4]P; soll(a[3].x + a[0].w, 0);
  a[1].x := i; a[2].w := 7; soll(a[1].x, i);
  soll(g(a[1]), i);
  var z: P := a[1];
  var b: [4]P; b[1].x := i + 100;
  soll(z.x, i); soll(a[1].x, i); soll(a[2].w, 7); soll(b[1].x, i + 100);
}
fn literal(i: int64) {
  var a: [4]int64 := [i, i + 1, i + 2, i + 3];
  var b: [4]int64 := [i + 10, i + 11, i + 12, i + 13];
  soll(a[0] + b[3], i + i + 13); soll(a[3], i + 3); soll(len(b), 4);
}
fn structs(i: int64) {
  var t: P := mk(i);
  var u: P := P{x: i + 1, y: 2, z: 3, w: 4};
  var v: P := mk(i + 2);
  soll(t.x, i); soll(u.x + u.w, i + 5); soll(v.x, i + 2); soll(u.y + u.z, 5);
  var lit: [2]P := [t, v];
  t.y := 5; soll(lit[0].x, i); soll(lit[0].y, 0); soll(lit[1].x, i + 2);
  var k: int64 := 0;
  while (k < 2) { var s: P := mk(k); soll(s.x, k); k := k + 1; }
}
fn main(): int64 {
  var i: int64 := 0;
  while (i < @N@) { felder(i); literal(i); structs(i); rueck(i); zuw(i); i := i + 1; }
  PrintInt(fehler);
  return 0;
}
LYX
for t in arm64 riscv64; do
  case $t in arm64) q=$QEMU_ARM64;; *) q=$QEMU_RISCV64;; esac
  [ -n "$q" ] || { echo "SKIP: qemu fuer $t fehlt"; continue; }
  k=""
  for n in 2000 100000; do
    sed "s/@N@/$n/" "$TMP/m.lyx" > "$TMP/n.lyx"
    (ulimit -v 4000000; timeout 120 "$LYXC" --std-path="$ROOT" "$TMP/n.lyx" --target=$t -o "$TMP/n") >"$TMP/log" 2>&1 \
      || { echo "FAIL $t: uebersetzt nicht: $(grep -m1 -i error "$TMP/log")"; FAIL=1; break; }
    out=$( (ulimit -c 0 -v 8000000; /usr/bin/time -f %M -o "$TMP/rss" timeout 60 $q "$TMP/n") 2>&1 ); rc=$?
    [ "$rc:$out" = "0:0" ] || { echo "FAIL $t N=$n: rc=$rc Fehlerzahl=$out"; FAIL=1; break; }
    r=$(tail -1 "$TMP/rss")
    if [ -z "$k" ]; then k=$r
    elif [ $((r - k)) -lt 3000 ]; then echo "PASS $t: ${k} -> ${r} KB"
    else echo "FAIL $t: Speicher waechst ${k} -> ${r} KB"; FAIL=1; fi
  done
done
exit $FAIL
