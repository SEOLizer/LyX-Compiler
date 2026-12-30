#!/usr/bin/env bash
# tests/struct_array_frei_4148_test.sh -- #4148: x86 `var a: [N]S` hielt je Aufruf
# eine Seite. Beide Seiten: entkommene Elemente behalten ihren Wert, und der
# Spitzenspeicher waechst nicht.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/m.lyx" <<'LYX'
import std.io;
type P = struct { x: int64; y: int64; z: int64; w: int64; };
type I = struct { v: int64; };
type O = struct { sub: I; k: int64; };
var keep: P;
var fehler: int64 := 0;
fn soll(a: int64, b: int64) { if (a != b) { fehler := fehler + 1; PrintInt(a); PrintLn(""c); } }
fn elem(i: int64): P { var a: [4]P; a[1].x := i; return a[1]; }
fn zuw(i: int64): int64 { var z: P; var a: [4]P; a[2].x := i; z := a[2]; var b: [4]P; b[2].x := 1; return z.x; }
fn glob(i: int64) { var a: [4]P; a[3].x := i; keep := a[3]; }
fn dreh(i: int64): int64 { var a: [4]P; a[0].x := i; a[1] := a[0]; return a[1].x; }
fn felder(i: int64): int64 { var a: [4]P; a[0].x := i; a[3].w := 1; return a[0].x + a[3].w + a[2].y; }
fn tief(i: int64): int64 { var out: I; if (i >= 0) { var a: [2]O; a[0].sub.v := i; out := a[0].sub; } var b: [2]O; b[0].sub.v := 77; return out.v; }
fn main(): int64 {
  var p: P := elem(5); var q: P := elem(6); soll(p.x, 5); soll(q.x, 6);
  glob(9); var i: int64 := 0;
  while (i < 100) { soll(zuw(i), i); soll(dreh(i), i); soll(tief(i), i); i := i + 1; }
  i := 0; while (i < @N@) { soll(felder(i), i + 1); i := i + 1; }
  soll(keep.x, 9); soll(p.x, 5);
  PrintInt(fehler); return 0;
}
LYX
k=""
for n in 2000 100000; do
  sed "s/@N@/$n/" "$TMP/m.lyx" > "$TMP/n.lyx"
  (ulimit -v 4000000; timeout 120 "$LYXC" --std-path="$ROOT" "$TMP/n.lyx" -o "$TMP/n") >"$TMP/log" 2>&1 \
    || { echo "FAIL: uebersetzt nicht: $(grep -m1 -i error "$TMP/log")"; exit 1; }
  out=$( (ulimit -c 0 -v 4000000; /usr/bin/time -f %M -o "$TMP/rss" timeout 60 "$TMP/n") 2>&1 ); rc=$?
  [ "$rc:$out" = "0:0" ] || { echo "FAIL N=$n: rc=$rc Ausgabe=$out"; exit 1; }
  r=$(tail -1 "$TMP/rss")
  if [ -z "$k" ]; then k=$r
  elif [ $((r - k)) -lt 3000 ]; then echo "PASS x86_64: ${k} -> ${r} KB"
  else echo "FAIL x86_64: Speicher waechst ${k} -> ${r} KB"; exit 1; fi
done
