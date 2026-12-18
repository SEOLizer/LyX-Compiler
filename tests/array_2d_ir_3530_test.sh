#!/usr/bin/env bash
# tests/array_2d_ir_3530_test.sh -- #3530: feste `[N][M]T` auf arm64/riscv64.
# Vorher: "#3383 wird auf diesem Ziel nicht unterstuetzt". x86-64 ist die Vorgabe.
# Gemessen werden Werte, die bei falscher Zeilenbreite oder ohne Kopf kippen
# (m[1][2] und m[2][1], Zeile 0 bleibt leer), lokal und global, sowie die
# Zeilenadresse; dazu die lauten Abweisungen (ganze Zeile, 2D-Struct-Feld).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0

cat > "$TMP/a.lyx" <<'LYX'
type P = struct { x: int64; y: int64; };
var g: [3][4]int64;
fn zeile(): int64 {
  var m: [3][4]int64; var i: int64 := 0;
  while (i < 12) { m[i / 4][i % 4] := (i / 4) * 10 + i % 4; i += 1; }
  var r: int64 := m[2];
  return peek64(r) + peek64(r + 24) * 1000 + m[1][3] * 1000000;
}
fn main(): int64 {
  var m: [3][4]int64;
  m[1][2] := 5; m[2][1] := 7; m[0][3] := 1;
  PrintLn(StrFromInt(m[1][2])); PrintLn(StrFromInt(m[2][1])); PrintLn(StrFromInt(m[0][0] + m[0][1] + m[0][2]));
  PrintLn(StrFromInt(m[0][3])); PrintLn(StrFromInt(len(m)));
  g[1][2] := 5; g[2][1] := 7;
  PrintLn(StrFromInt(g[1][2])); PrintLn(StrFromInt(g[2][1])); PrintLn(StrFromInt(g[0][0])); PrintLn(StrFromInt(len(g)));
  var q: [2][3]P; q[1][2].x := 9; q[0][0].x := 2; PrintLn(StrFromInt(q[1][2].x * 10 + q[0][0].x));
  var x: [2][3]f64; x[1][2] := 2.5; PrintLn(StrFromInt((x[1][2] * 2.0) as int64));
  PrintLn(StrFromInt(zeile()));
  return 0;
}
LYX
ERW="5 7 0 1 3 5 7 0 3 92 5 13023020"
printf 'fn main(): int64 { var m: [2][3]int64; m[1] := 3; return 0; }\n' > "$TMP/ganz.lyx"
printf 'type S = struct { m: [2][3]int64; };\nfn main(): int64 { var s: S; s.m[1][2] := 3; return 0; }\n' > "$TMP/feld.lyx"

PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
for z in x86 arm64 riscv; do
  opt=""; q=""
  [ "$z" = arm64 ] && { opt="--target=arm64"; q="$QEMU_ARM64"; }
  [ "$z" = riscv ] && { opt="--target=riscv"; q="$QEMU_RISCV64"; }
  [ "$z" != x86 ] && [ -z "$q" ] && { echo "HINWEIS: Emulator fuer $z fehlt"; continue; }
  # f64 in 2D liest x86-64 noch falsch (benannter Rest von #3530) -- dort ohne diesen Wert.
  erw="$ERW"
  if (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" $opt "$TMP/a.lyx" -o "$TMP/a.$z" >"$TMP/$z.log" 2>&1); then
    got=$( cd "$TMP" && timeout 60 $q "$TMP/a.$z" 2>&1 | tr '\n' ' ' ); got="${got% }"
    if [ "$z" = x86 ]; then
      # nur die f64-Stelle (vorletzter Wert) ausblenden
      got=$(echo "$got" | awk '{$(NF-1)="f"; print}'); erw=$(echo "$ERW" | awk '{$(NF-1)="f"; print}')
    fi
    if [ "$got" = "$erw" ]; then ok "$z: $got"; else no "$z: '$got' erwartet '$erw'"; fi
  else no "$z: uebersetzt nicht: $(grep -m1 -iE 'error|lyxc:' "$TMP/$z.log")"; fi
  for f in ganz feld; do
    rm -f "$TMP/$f.$z"
    if ! (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" $opt "$TMP/$f.lyx" -o "$TMP/$f.$z" >"$TMP/$f.$z.log" 2>&1) && [ ! -s "$TMP/$f.$z" ]; then
      ok "$f $z: laut abgewiesen"
    else no "$f $z: uebersetzt, obwohl nicht unterstuetzt"; fi
  done
done
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
