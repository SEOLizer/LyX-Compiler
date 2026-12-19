#!/usr/bin/env bash
# tests/push_feld_3522_test.sh -- #3522: push/append/pop auf ein dynamisches Array-FELD (x86-64, arm64, riscv64)
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ulimit -c 0 2>/dev/null

# pruef <name> <datei> [flags] -- auf allen verfuegbaren Zielen rc 0 erwartet
pruef() {
  local z t rc
  for z in linux arm64 riscv64; do
    [ "$z" = arm64 ] && [ -z "$QEMU_ARM64" ] && { echo "HINWEIS: kein qemu-aarch64"; continue; }
    [ "$z" = riscv64 ] && [ -z "$QEMU_RISCV64" ] && { echo "HINWEIS: kein qemu-riscv64"; continue; }
    t=""; [ "$z" = linux ] || t="--target=$z"
    rm -f "$TMP/p.bin"
    ( cd "$TMP" && "$LYXC" "$2" --std-path="$ROOT" $t $3 -o "$TMP/p.bin" ) >"$TMP/c.log" 2>&1
    if [ ! -f "$TMP/p.bin" ]; then echo "FAIL $1 ($z) uebersetzt nicht: $(grep -m2 -i 'error\|lyxc:' "$TMP/c.log")"; FAIL=$((FAIL+1)); continue; fi
    case "$z" in
      linux) timeout 20 "$TMP/p.bin" ;;
      arm64) timeout 40 "$QEMU_ARM64" "$TMP/p.bin" ;;
      riscv64) timeout 40 "$QEMU_RISCV64" "$TMP/p.bin" ;;
    esac >/dev/null 2>&1; rc=$?
    if [ "$rc" = 0 ]; then echo "PASS $1 ($z)"; PASS=$((PASS+1)); else echo "FAIL $1 ($z): Pruefung $rc"; FAIL=$((FAIL+1)); fi
  done
}
cat > "$TMP/feld.lyx" <<'E'
unit main;
type P = struct { x: int64; y: int64; };
type H = class { arr: int64[]; fa: Array<f64>; ps: P[]; n: int64;
  pub fn add(v: int64) { self.arr.push(v); } };
type O = class { h: H; };
var gh: H;
fn main(): int64 {
  var h: H := new H(); h.n := 77;
  var i: int64 := 0; while (i < 3000) { h.add(i); i := i + 1; }
  if (len(h.arr) != 3000) { return 1; }
  if (h.arr[2999] != 2999) { return 2; }
  if (h.arr.pop() != 2999) { return 3; }
  if (len(h.arr) != 2999) { return 4; }
  if (pop(h.arr) != 2998) { return 5; }
  h.fa.push(1.5); h.fa.append(2.5);
  if (h.fa[0] + h.fa[1] != 4.0) { return 6; }
  var p: P; i := 0; while (i < 600) { p.x := i; p.y := i * 2; h.ps.push(p); i := i + 1; }
  if (len(h.ps) != 600) { return 7; }
  if (h.ps[599].y != 1198) { return 8; }
  var o: O := new O(); o.h := new H();
  append(o.h.arr, 9);
  if (o.h.arr[0] != 9) { return 9; }
  if (h.n != 77) { return 10; }
  gh := new H(); gh.arr.push(4); if (gh.arr[0] != 4) { return 11; }
  var hs: [2]H; hs[1] := new H(); hs[1].arr.push(8); if (hs[1].arr[0] != 8) { return 12; }
  return 0;
}
E
pruef "push/pop auf Feldern" feld.lyx
cat > "$TMP/werk.lyx" <<'E'
unit werk;
pub type P = struct { x: int64; y: int64; };
pub type K = class { arr: int64[]; ps: P[]; };
E
cat > "$TMP/fremd.lyx" <<'E'
unit main;
import werk;
fn main(): int64 {
  var k: K := new K(); k.arr.push(1); k.arr.push(2);
  if (len(k.arr) != 2 || k.arr[1] != 2) { return 1; }
  var p: P; var i: int64 := 0; while (i < 700) { p.x := i; p.y := i + 1; k.ps.push(p); i := i + 1; }
  if (k.ps[699].y != 700) { return 2; }
  return 0;
}
E
pruef "Feld einer importierten Klasse" fremd.lyx

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
