#!/usr/bin/env bash
# tests/sema_zeiger_rest_3878_test.sh -- #3878 (Rest von #2813/#2837):
#   A. geerbte ^T-Felder: `self.p^` in einer Ableitung, deren Basis (gleiche Datei, auch
#      mehrstufig) das Feld traegt -- Wirkung gemessen (Wert ueber den Zeiger gelesen).
#   C. `^T[N]` mit f64/f32/schmalen Ganzzahlen, `p^[i] :=` mit Typpruefung.
#   B. Zuweisung an ein Array-ELEMENT wird auf den Wert-Typ geprueft (`a[0] := "abc"c` auf
#      `int64[4]`, auch Feld-Array); Gegenseite: passende Werte, 0/null und Ableitungen gehen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
laeuft() { cat > "$T/$1.lyx"; if (cd "$T" && "$LYXC" --std-path="$ROOT" $1.lyx -o $1.bin) >"$T/$1.log" 2>&1; then
    (cd "$T" && ./$1.bin >/dev/null 2>&1); rc=$?; [ "$rc" = "$2" ] && ok "$1: rc $2" || nok "$1: rc=$rc (erwartet $2)"
  else nok "$1: uebersetzt nicht: $(grep -m1 error "$T/$1.log")"; fi; }
lehnt() { cat > "$T/$1.lyx"; if (cd "$T" && "$LYXC" --std-path="$ROOT" $1.lyx -o $1.bin) >"$T/$1.log" 2>&1; then nok "$1: angenommen"
  elif grep -q "$2" "$T/$1.log"; then ok "$1: abgewiesen"; else nok "$1: falsche Meldung: $(grep -m1 error "$T/$1.log")"; fi; }
laeuft geerbt 10 <<'E'
type Basis = class { p: ^int64; };
type Mitte = class extends Basis { r: int64; };
type Kind = class extends Mitte { q: ^int64; fn Get(): int64 { return self.q^ + self.p^; } };
fn main(): int64 { var k: Kind := new Kind(); var x: int64 := 5; k.p := @x; k.q := @x; return k.Get(); }
E
lehnt elem_pchar "erwartet" <<'E'
fn main(): int64 { var a: int64[4]; a[0] := "abc"c; return 0; }
E
lehnt elem_feld "erwartet" <<'E'
type S = struct { v: int64[4]; };
fn main(): int64 { var s: S; s.v[1] := "abc"c; return 0; }
E
lehnt elem_struct "erwartet" <<'E'
type A = struct { x: int64; };
fn main(): int64 { var a: A[2]; a[0] := 5; return 0; }
E
lehnt elem_ident "anderer benannter Typ" <<'E'
type A = struct { x: int64; };
type B = struct { x: int64; };
fn main(): int64 { var a: A[2]; var b: B; a[0] := b; return 0; }
E
laeuft elem_gut 6 <<'E'
type Basis = class { v: int64; };
type Kind = class extends Basis { w: int64; };
fn main(): int64 {
  var a: int64[4]; a[0] := 1; a[1] := a[0] + 2;
  var s: pchar[2]; s[0] := "x"c; s[1] := "y"c;
  var o: Basis[2]; o[0] := new Kind(); o[1] := new Basis();
  var f: f64[2]; f[0] := 1.5; var u: uint8[2]; u[0] := 3;
  return a[1] + u[0];
}
E
# Element-Zuweisung ueber `p^[i]` (vorher angenommen)
lehnt elem_zeigerfeld "erwartet" <<'E'
fn main(): int64 { var a: int64[4]; var p: ^int64[4] := @a; p^[0] := "abc"c; return 0; }
E
# ^T[N] mit f64 und schmalen Ganzzahlen: dieselben Werte wie ueber a[i] (x86: Umrechnung und Kuerzen)
cat > "$T/zf.lyx" <<'E'
fn main(): int64 {
  var a: f64[4]; var p: ^f64[4] := @a; p^[1] := 3; var x: f64 := 2.5; p^[2] := x;
  var b: int8[4]; var q: ^int8[4] := @b; q^[1] := 200;
  var c: uint8[4]; var qc: ^uint8[4] := @c; qc^[2] := 200;
  var h: int16[4]; var qh: ^int16[4] := @h; h[0] := -5;
  var f: f32[4]; var pf: ^f32[4] := @f; pf^[3] := 1.5;
  PrintFloat(a[1] + p^[2]); PrintLn(""c); PrintInt(b[1]); PrintLn(""c); PrintInt(qc^[2] + c[2]); PrintLn(""c);
  PrintInt(qh^[0]); PrintLn(""c); PrintFloat(pf^[3] as f64); PrintLn(""c); return 0;
}
E
. "$ROOT/tests/lib/qemu.sh"
ERW="$(printf '5.500000\n-56\n400\n-5\n1.500000')"
for z in "x86_64 -" "arm64 ${QEMU_ARM64:-false}" "riscv64 ${QEMU_RISCV64:-false}"; do
  set -- $z; [ "$2" = - ] && q="" || q="$2"
  [ -n "$q" ] && ! command -v "$q" >/dev/null 2>&1 && { echo "SKIP $1"; continue; }
  if "$LYXC" --std-path="$ROOT" --target=$1 "$T/zf.lyx" -o "$T/zf" >"$T/zf.log" 2>&1; then
    got="$($q "$T/zf" 2>&1)"; [ "$got" = "$ERW" ] && ok "$1 ^T[N] f64/schmal" || nok "$1 ^T[N]: $(echo "$got" | tr '\n' ' ')"
  else nok "$1 ^T[N] baut nicht: $(grep -m1 error "$T/zf.log")"; fi
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
