#!/usr/bin/env bash
# tests/global_struct_kopie_4060_test.sh -- #4060: `var g2: P := g;` auf Modulebene KOPIERT (auch arm64/riscv64),
# auch wenn die Quelle erst weiter unten steht.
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

cat > "$TMP/gi.lyx" <<'E'
type P = struct { x: int64; };
var g: P;
var g2: P := g;
fn main(): int64 { g.x := 2; PrintInt(g2.x); return 0; }
E
pruef gi "0"
cat > "$TMP/gl2.lyx" <<'E'
type Y = struct { v: int64; };
type A = struct { ys: [2]Y; };
type O = struct { a: A; };
var g: A;
var o: O;
var ga: [2]A;
var gn: [2][2]A;
var g2: A := g;
fn main(): int64 { g.ys[1].v := 2; o.a.ys[1].v := 3; ga[1].ys[1].v := 4; gn[1][1].ys[0].v := 5; PrintInt(g.ys[1].v*1000+o.a.ys[1].v*100+ga[1].ys[1].v*10+gn[1][1].ys[0].v); PrintInt(g2.ys[1].v); g2 := g; g.ys[1].v := 7; PrintInt(g2.ys[1].v); PrintStr("\n"); return 0; }
E
pruef gl2 "234502"
cat > "$TMP/quelle.lyx" <<'E'
pub type P = struct { x: int64; };
pub var ug: P;
pub var ug2: P := ug;
pub fn setze() { ug.x := 8; }
pub fn lies(): int64 { return ug2.x; }
E
cat > "$TMP/unit.lyx" <<'E'
import quelle;
var k: P := ug;
fn main(): int64 { setze(); PrintInt(k.x); PrintInt(lies()); PrintStr("\n"); return 0; }
E
pruef unit "00"
cat > "$TMP/reihe.lyx" <<'E'
type P = struct { x: int64; };
type F = struct { ys: [2]P; };
fn mach(): P { var p: P; p.x := 6; return p; }
var h: [2]P;
var vor: P := spaet;
var spaet: P;
var e: P := h[1];
var m: P := mach();
var f: F;
var f2: F := f;
var fi: P := f.ys[1];
fn main(): int64 { spaet.x := 1; h[1].x := 2; f.ys[1].x := 3; PrintInt(vor.x); PrintInt(e.x); PrintInt(m.x); PrintInt(f2.ys[1].x); PrintInt(fi.x); PrintStr("\n"); return 0; }
E
pruef reihe "00600"
exit $FAIL
