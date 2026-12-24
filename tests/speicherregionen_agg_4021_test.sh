#!/usr/bin/env bash
# tests/speicherregionen_agg_4021_test.sh -- #4021: feste Arrays und Structs als Modulvariablen
# in Speicherregionen. Gemessen: die Bytes liegen innerhalb der Region (Abstand zur ersten
# Zelle), Werte lesen/schreiben, Ueberlauf und Ganz-Zuweisung werden abgewiesen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
printf 'region SRAM size=32768\nregion ROM size=4096 ro\nregion KLEIN size=64\n' > "$TMP/p.txt"

# Rueckgabe 0 = alles richtig, sonst die Nummer der ersten falschen Pruefung.
cat > "$TMP/a.lyx" <<'LYX'
unit main;
type P = struct { x: int64; y: int64; };
var erst: int64 region SRAM := 1;
var a: [4]int64 region SRAM := [1, 2, 3, 4];
var z: [100]int64 region SRAM;
var m: [2][3]int64 region SRAM;
var kurz: [8]int8 region SRAM;
var s: P region SRAM;
var q: [2]P region SRAM;
var lz: [2]int64 region SRAM := [eins(), 2];
var letzt: int64 region SRAM := 7;
var aussen: [4]int64;
fn eins(): int64 { return 41; }
var basis: int64 := 0;
fn drin(p: int64): bool { var d: int64 := p - basis; return d >= 0 && d < 32768; }
fn main(): int64 {
  basis := @erst;
  if (!drin(a as int64)) { return 1; }
  if (!drin(z as int64)) { return 2; }
  if (!drin(m as int64)) { return 3; }
  if (!drin(kurz as int64)) { return 4; }
  if (!drin(s as int64)) { return 5; }
  if (!drin(q as int64)) { return 6; }
  if (drin(aussen as int64)) { return 7; }
  if (a[0] + a[3] != 5) { return 8; }
  var i: int64 := 0;
  while (i < 100) { z[i] := i; i := i + 1; }
  m[1][2] := 55; kurz[7] := 0 - 3; s.x := 11; s.y := 12; q[0].x := 21; q[1].y := 22; a[2] := 33;
  if (z[99] != 99 || z[0] != 0) { return 9; }
  if (m[1][2] != 55 || m[0][0] != 0) { return 10; }
  if (kurz[7] != 0 - 3 || kurz[6] != 0) { return 11; }
  if (s.x + s.y != 23) { return 12; }
  if (q[0].x + q[1].y != 43 || q[1].x != 0) { return 13; }
  if (a[2] + a[1] != 35) { return 14; }
  if (erst != 1 || letzt != 7) { return 15; }
  if (!drin(lz as int64) || lz[0] + lz[1] != 43) { return 16; }
  return 0;
}
LYX
ZIELE="linux"
[ -n "$QEMU_ARM64" ] && ZIELE="$ZIELE arm64"
[ -n "$QEMU_RISCV64" ] && ZIELE="$ZIELE riscv64"
for z in $ZIELE; do
  run=""; [ $z = arm64 ] && run="$QEMU_ARM64"; [ $z = riscv64 ] && run="$QEMU_RISCV64"
  if "$LYXC" --std-path="$ROOT" --target=$z --speicherprofil="$TMP/p.txt" "$TMP/a.lyx" -o "$TMP/a.$z" >"$TMP/cc" 2>&1; then
    ( ulimit -v 2000000; timeout 30 $run "$TMP/a.$z" ); rc=$?
    [ $rc = 0 ] && ok "$z lage-und-werte" || no "$z lage-und-werte" "Pruefung $rc"
  else no "$z lage-und-werte" "$(grep -i error "$TMP/cc" | head -2)"; fi
done

# weg NAME MELDUNG QUELLE: auf jedem Ziel abgewiesen
weg() {
  printf 'unit main;\ntype P = struct { x: int64; };\ntype K = class { x: int64; };\n%s\n' "$3" > "$TMP/$1.lyx"
  for z in $ZIELE; do
    if "$LYXC" --std-path="$ROOT" --target=$z --speicherprofil="$TMP/p.txt" "$TMP/$1.lyx" -o "$TMP/$1.bin" >"$TMP/cc" 2>&1; then no "$z $1" "uebersetzt"
    elif grep -q "$2" "$TMP/cc"; then ok "$z $1"; else no "$z $1" "$(grep -i error "$TMP/cc" | head -2)"; fi
  done
}
weg voll "kein Platz" 'var a: [9]int64 region KLEIN; fn main(): int64 { return 0; }'
weg voll2 "kein Platz" 'var x: int64 region KLEIN; var a: [8]int64 region KLEIN; fn main(): int64 { return 0; }'
weg ro "ro-Region nimmt nur Skalare" 'var a: [2]int64 region ROM; fn main(): int64 { return 0; }'
weg ganz "feld- oder elementweise" 'var a: [2]int64 region SRAM; var b: [2]int64; fn main(): int64 { a := b; return 0; }'
weg ganzs "feld- oder elementweise" 'var s: P region SRAM; var t: P; fn main(): int64 { s := t; return 0; }'
weg klasse "nur ganzzahlige Typen" 'var k: K region SRAM; fn main(): int64 { return 0; }'
weg dyn "region" 'var d: array<int64> region SRAM; fn main(): int64 { return 0; }'
weg red "redundant" '@redundant var a: [2]int64 region SRAM; fn main(): int64 { return 0; }'
weg laufzeit "Anfangswert" 'fn f(): P { var p: P; return p; } var s: P region SRAM := f(); fn main(): int64 { return 0; }'
weg move "kein Aggregat" 'var a: [2]int64 region SRAM; fn main(): int64 { var v: int64 := 1; move v to a; return 0; }'

# Importierte Typnamen: sema laesst sie durch, die Codegens muessen sie pruefen.
printf 'unit ex;\npub type IK = class { x: int64; };\npub type IS = struct { x: int64; y: int64; };\n' > "$TMP/ex.lyx"
printf 'unit main;\nimport ex;\nvar k: IK region SRAM;\nfn main(): int64 { return 0; }\n' > "$TMP/ik.lyx"
printf 'unit main;\nimport ex;\nvar erst: int64 region SRAM;\nvar s: IS region SRAM;\nfn main(): int64 { var b: int64 := @erst; s.y := 4; var d: int64 := (s as int64) - b; if (d < 0 || d >= 32768) { return 1; } return s.y - 4; }\n' > "$TMP/is.lyx"
for z in $ZIELE; do
  run=""; [ $z = arm64 ] && run="$QEMU_ARM64"; [ $z = riscv64 ] && run="$QEMU_RISCV64"
  if "$LYXC" --std-path="$ROOT" -I "$TMP" --target=$z --speicherprofil="$TMP/p.txt" "$TMP/ik.lyx" -o "$TMP/ik" >"$TMP/cc" 2>&1; then no "$z importierte-klasse" "uebersetzt"
  elif grep -q "region" "$TMP/cc"; then ok "$z importierte-klasse"; else no "$z importierte-klasse" "$(grep -i error "$TMP/cc" | head -2)"; fi
  if "$LYXC" --std-path="$ROOT" -I "$TMP" --target=$z --speicherprofil="$TMP/p.txt" "$TMP/is.lyx" -o "$TMP/is" >"$TMP/cc" 2>&1; then
    ( timeout 30 $run "$TMP/is" ); rc=$?; [ $rc = 0 ] && ok "$z importiertes-struct" || no "$z importiertes-struct" "rc=$rc"
  else no "$z importiertes-struct" "$(grep -i error "$TMP/cc" | head -2)"; fi
done

# Formen mit eigener Groessenrechnung; der Nachbar dahinter darf nicht ueberschrieben werden.
cat > "$TMP/f.lyx" <<'LYX'
unit main;
con N: int64 := 5;
var erst: int64 region SRAM := 1;
var a: [2][3]int64 region SRAM;
var na: int64 region SRAM := 100;
var b: [N]int64 region SRAM := [1, 2, 3, 4, 5];
var nb: int64 region SRAM := 101;
var c: [N]int64 region SRAM;
var nc: int64 region SRAM := 102;
var d: [4]int8 region SRAM := [1, 0 - 2, 3, 4];
var nd: int64 region SRAM := 103;
fn main(): int64 {
  var basis: int64 := @erst;
  var i: int64 := 0;
  while (i < 5) { c[i] := i + 1; i := i + 1; }
  a[0][0] := 1; a[1][2] := 6;
  if (a[0][0] != 1 || a[1][2] != 6) { return 1; }
  a[1][2] := 60; b[4] := 50; d[3] := 0 - 4;
  if (na != 100 || a[1][2] != 60) { return 2; }
  if (b[0] + b[4] != 51 || nb != 101) { return 3; }
  if (c[0] + c[4] != 6 || nc != 102) { return 4; }
  if (d[0] != 1 || d[1] != 0 - 2 || d[3] != 0 - 4 || nd != 103) { return 5; }
  if ((a as int64) - basis < 0 || (a as int64) - basis >= 32768) { return 6; }
  if ((c as int64) - basis < 0 || (c as int64) - basis >= 32768) { return 7; }
  if ((d as int64) - basis < 0 || (d as int64) - basis >= 32768) { return 8; }
  return 0;
}
LYX
for z in $ZIELE; do
  run=""; [ $z = arm64 ] && run="$QEMU_ARM64"; [ $z = riscv64 ] && run="$QEMU_RISCV64"
  if "$LYXC" --std-path="$ROOT" --target=$z --speicherprofil="$TMP/p.txt" "$TMP/f.lyx" -o "$TMP/f.$z" >"$TMP/cc" 2>&1; then
    ( ulimit -v 2000000; timeout 30 $run "$TMP/f.$z" ); rc=$?; [ $rc = 0 ] && ok "$z formen" || no "$z formen" "Pruefung $rc"
  else no "$z formen" "$(grep -i error "$TMP/cc" | head -2)"; fi
done
weg flach2d "keinen Anfangswert" 'var a: [2][2]int64 region SRAM := [[1,2],[3,4]]; fn main(): int64 { return 0; }'
weg structlit "region" 'var q: [2]P region SRAM := [new P(), new P()]; fn main(): int64 { return 0; }'

# lyxos unter dem LBF-Lader (nur Ganzzahl; die Bloecke liegen im Abbild, nichts wird alloziert).
cat > "$TMP/lx.lyx" <<'LYX'
type P = struct { x: int64; y: int64; };
var erst: int64 region SRAM := 1;
var z: [8]int64 region SRAM;
var s: P region SRAM;
var q: [2]P region SRAM;
var letzt: int64 region SRAM := 7;
fn main(): int64 {
  var i: int64 := 0;
  while (i < 8) { z[i] := i; i := i + 1; }
  s.x := 2; q[1].y := 5;
  if ((z as int64) - @erst < 0 || (z as int64) - @erst >= 32768) { return 1; }
  return z[7] + s.x + q[1].y + letzt + erst;
}
LYX
if "$LYXC" --std-path="$ROOT" --target=lyxos --speicherprofil="$TMP/p.txt" "$TMP/lx.lyx" -o "$TMP/lx.lbf" >"$TMP/cc" 2>&1; then
  printf 'import src.tools.lbf.loader;\nfn main(): int64 { lbf_run("%s/lx.lbf"c); return 111; }\n' "$TMP" > "$TMP/lr.lyx"
  "$LYXC" --std-path="$ROOT" --target=linux "$TMP/lr.lyx" -o "$TMP/lr" >"$TMP/cc" 2>&1
  ( ulimit -v 2000000; timeout 30 "$TMP/lr" ); rc=$?; [ $rc = 22 ] && ok "lyxos lage-und-werte" || no "lyxos lage-und-werte" "rc=$rc"
else no "lyxos lage-und-werte" "$(grep -i error "$TMP/cc" | head -2)"; fi

NODE="$(command -v node || command -v nodejs)"
if [ -n "$NODE" ]; then
  sed -n '/^cat > "\$TMP\/wirt.mjs"/,/^EOF/p' "$ROOT/tests/wasm32_2121_test.sh" | sed '1d;$d' > "$TMP/wirt.mjs"
  if "$LYXC" --std-path="$ROOT" --target=wasm32 --speicherprofil="$TMP/p.txt" "$TMP/a.lyx" -o "$TMP/a.wasm" >"$TMP/cc" 2>&1; then
    timeout 30 "$NODE" "$TMP/wirt.mjs" "$TMP/a.wasm" main >"$TMP/w" 2>&1; rc=$?
    [ $rc = 0 ] && ok "wasm32 lage-und-werte" || no "wasm32 lage-und-werte" "rc=$rc $(head -2 "$TMP/w")"
  else no "wasm32 lage-und-werte" "$(grep -i error "$TMP/cc" | head -2)"; fi
fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
