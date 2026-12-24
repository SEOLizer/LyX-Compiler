#!/usr/bin/env bash
# tests/inline_feld_arg_3810_test.sh -- #3810: ein inline liegendes Array-Feld (`h.a`) als
# Argument fuer einen Array-Parameter. Der Parameter erwartet den {cap,len}-Kopf eines
# eigenen Arrays; das Feld hat keinen. Vorher: feste Form (`int64[4]`, `[4]int64`)
# uebersetzte und endete mit SIGSEGV (rc 139); `array<T>` wurde schon abgewiesen.
# Ein festes Feld geht an einen Parameter T[N] als Kopie hin und zurueck (Wert gemessen, alle Ziele);
# abgewiesen bleibt, was die Kopie nicht traegt (Ablage des Parameters, Methode, andere Form).
# Ein `array<T>`-/`T[]`-Feld traegt einen Kopf und geht durch (Wert gemessen).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
H='type H = struct { n: int64; a: [4]int64; };'
nein() {
  printf '%s\nfn sum(x: %s): int64 { return x[0] + x[1]; }\nfn main(): int64 { var h: H; h.a[0] := 1; h.a[1] := 2; PrintInt(sum(h.a)); return 0; }\n' "$H" "$2" > "$TMP/$1.lyx"
  "$LYXC" "$TMP/$1.lyx" -o "$TMP/$1" >/dev/null 2>"$TMP/$1.err"; rc=$?
  if [ $rc -ne 0 ] && grep -q "Feld als Argument fuer einen Array-Parameter" "$TMP/$1.err"; then echo "PASS $2 abgewiesen"; else echo "FAIL $2: rc=$rc $(grep -m1 -i error "$TMP/$1.err")"; FAIL=1; fi
}
nein f3 'array<int64>'
printf 'fn sum(x: int64[4]): int64 { return x[0] + x[1]; }\nfn main(): int64 { var a: int64[4]; a[0] := 1; a[1] := 2; PrintInt(sum(a)); return 0; }\n' > "$TMP/ok.lyx"
"$LYXC" "$TMP/ok.lyx" -o "$TMP/ok" >/dev/null 2>&1 || { echo "FAIL lokales Array: uebersetzt nicht"; FAIL=1; }
got="$("$TMP/ok" 2>&1)"
if [ "$got" = 3 ]; then echo "PASS lokales Array als Argument"; else echo "FAIL lokales Array: '$got'"; FAIL=1; fi
printf '%s\ntype C = class { virtual fn s(x: int64[4]): int64 { return x[0]; } };\nfn main(): int64 { var h: H; var c: C := new C(); return c.s(h.a); }\n' "$H" > "$TMP/m.lyx"
if ! "$LYXC" "$TMP/m.lyx" -o "$TMP/m" >/dev/null 2>"$TMP/m.err" && grep -q "Feld als Argument fuer einen Array-Parameter" "$TMP/m.err"; then echo "PASS virtuelle Methode: festes Feld abgewiesen"; else echo "FAIL Methode: festes Feld angenommen"; FAIL=1; fi
cat > "$TMP/dyn.lyx" <<'LYX'
type H = struct { a: array<int64>; b: int64[]; };
type G = struct { h: H; };
type K = class { fn m(x: array<int64>): int64 { return len(x); } };
fn sum(x: array<int64>): int64 { var t: int64 := 0; var i: int64 := 0; while (i < len(x)) { t += x[i]; i += 1; } return t; }
fn main(): int64 { var h: H; push(h.a, 1); push(h.a, 2); push(h.b, 4); var g: G; push(g.h.a, 8); var k: K := new K();
  PrintInt(sum(h.a) + sum(h.b) + sum(g.h.a) + k.m(h.a) * 100); return 0; }
LYX
"$LYXC" "$TMP/dyn.lyx" -o "$TMP/dyn" >"$TMP/dyn.err" 2>&1 || { echo "FAIL array<T>-Feld: $(grep -m1 error "$TMP/dyn.err")"; FAIL=1; }
got="$("$TMP/dyn" 2>&1)"
if [ "$got" = 215 ]; then echo "PASS array<T>-/T[]-Feld als Argument"; else echo "FAIL array<T>-Feld: '$got'"; FAIL=1; fi
# Weitere Wege: importierte Funktion, super.M, Struct-Array-Feld in die feste Form.
printf 'unit fb;\npub type HI = struct { a: array<int64>; };\npub fn s4(x: int64[4]): int64 { return x[0]; }\npub fn sd(x: array<int64>): int64 { return len(x); }\n' > "$TMP/fb.lyx"
abw() { printf '%s\n' "$2" > "$TMP/$1.lyx"
  if "$LYXC" "$TMP/$1.lyx" -I "$TMP" -o "$TMP/$1" >"$TMP/$1.err" 2>&1; then echo "FAIL $1 angenommen"; FAIL=1
  elif grep -q "$3" "$TMP/$1.err"; then echo "PASS $1 abgewiesen"; else echo "FAIL $1: $(grep -m1 error "$TMP/$1.err")"; FAIL=1; fi; }
abw importiert 'import fb;
type H = struct { a: int64[4]; };
fn main(): int64 { var h: H; return s4(h.a); }' 'Feld als Argument'
abw super 'type H = struct { a: int64[4]; };
type B = class { virtual fn s(x: int64[4]): int64 { return x[0]; } };
type C = class extends B { override fn s(x: int64[4]): int64 { var h: H; return super.s(h.a); } };
fn main(): int64 { var c: C := new C(); var a: int64[4]; return c.s(a); }' 'Feld als Argument'
abw structfeld 'type S = struct { a: int64; b: int64; };
type H = struct { a: array<S>; };
fn f(x: S[4]): int64 { return x[1].a; }
fn main(): int64 { var h: H; return f(h.a); }' '#3796'
printf 'import fb;\nfn main(): int64 { var h: HI; push(h.a, 1); push(h.a, 2); var a: int64[4]; a[0] := 5; return sd(h.a) * 10 + s4(a); }\n' > "$TMP/imp.lyx"
"$LYXC" "$TMP/imp.lyx" -I "$TMP" -o "$TMP/imp" >"$TMP/imp.err" 2>&1; "$TMP/imp"; rc=$?
if [ $rc = 25 ]; then echo "PASS importiertes array<T>-Feld"; else echo "FAIL importiertes array<T>-Feld rc=$rc $(grep -m1 error "$TMP/imp.err")"; FAIL=1; fi
# Uebergabe: Wert, Rueckschreiben (auch ueber eine weitere Funktion, verschachteltes Struct, self,
# f64, pchar), Schleife (kein Stapel-/Speicherzuwachs).
cat > "$TMP/ue.lyx" <<'LYX'
type In = struct { a: int64[4]; };
type H = struct { n: int64; a: [4]int64; i: In; f: f64[2]; s: pchar[2]; };
fn sum(x: int64[4]): int64 { return x[0] + x[1] + x[2] + x[3] + len(x) * 1000; }
fn setz(x: [4]int64) { x[0] := 9; x[3] := x[1] + 40; }
fn weiter(x: int64[4]) { setz(x); }
fn sf(x: f64[2]) { x[1] := x[0] + 0.5; }
fn ss(x: pchar[2]) { x[1] := x[0]; }
fn id(n: int64): int64 { return n; }
fn ret(h: H): int64 { return sum(h.a); }
type C = class { a: int64[4]; fn g(): int64 { setz(self.a); return sum(self.a); } };
fn main(): int64 {
  var h: H; h.a[0] := 1; h.a[1] := 2; h.a[2] := 3; h.a[3] := 4; h.i.a[1] := 5; h.f[0] := 2.0; h.s[0] := "ja"c;
  PrintInt(sum(h.a)); PrintLn(""c);
  weiter(h.a); PrintInt(h.a[0] * 100 + h.a[3]); PrintLn(""c);
  setz(h.i.a); PrintInt(h.i.a[0] * 100 + h.i.a[3]); PrintLn(""c);
  sf(h.f); PrintFloat(h.f[1]); PrintLn(""c); ss(h.s); PrintLn(h.s[1]);
  PrintInt(id(sum(h.a)) + ret(h)); PrintLn(""c);
  var c: C := new C(); PrintInt(c.g()); PrintLn(""c);
  var i: int64 := 0; while (i < 200000) { setz(h.a); i += 1; } PrintInt(h.a[3]); PrintLn(""c);
  return 0;
}
LYX
. "$ROOT/tests/lib/qemu.sh"
ERW="$(printf '4010\n942\n945\n2.500000\nja\n8112\n4049\n42')"
for z in "x86_64 -" "arm64 ${QEMU_ARM64:-false}" "riscv64 ${QEMU_RISCV64:-false}"; do
  set -- $z; [ "$2" = - ] && q="" || q="$2"
  [ -n "$q" ] && ! command -v "$q" >/dev/null 2>&1 && { echo "SKIP $1"; continue; }
  if "$LYXC" "$TMP/ue.lyx" --target=$1 -o "$TMP/ue" >"$TMP/ue.err" 2>&1; then
    if [ -z "$q" ]; then got="$(ulimit -v 200000; "$TMP/ue" 2>&1)"; else got="$($q "$TMP/ue" 2>&1)"; fi
    if [ "$got" = "$ERW" ]; then echo "PASS $1 Uebergabe festes Feld"; else echo "FAIL $1 Uebergabe: $(echo "$got" | tr '\n' ' ')"; FAIL=1; fi
  else echo "FAIL $1 Uebergabe baut nicht: $(grep -m1 error "$TMP/ue.err")"; FAIL=1; fi
done
# Abgewiesen: Parameter wird behalten (Modulvariable, return, push, Feld), Objekt global oder doppelt.
ab() { printf '%s\n' "type H = struct { a: int64[4]; };" "$2" > "$TMP/$1.lyx"
  if "$LYXC" "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.err" 2>&1; then echo "FAIL $1 angenommen"; FAIL=1
  elif grep -q "Feld als Argument" "$TMP/$1.err"; then echo "PASS $1 abgewiesen"; else echo "FAIL $1: $(grep -m1 error "$TMP/$1.err")"; FAIL=1; fi; }
ab global 'var g: int64[4]; fn f(x: int64[4]) { g := x; } fn main(): int64 { var h: H; f(h.a); return 0; }'
ab zurueck 'fn f(x: int64[4]): int64[4] { return x; } fn main(): int64 { var h: H; var y: int64[4] := f(h.a); return 0; }'
ab liste 'fn f(x: int64[4]) { var l: array<int64[4]>; push(l, x); } fn main(): int64 { var h: H; f(h.a); return 0; }'
ab gobj 'var gh: H; fn f(x: int64[4]) { x[0] := gh.n; } fn main(): int64 { f(gh.a); return 0; }'
ab doppelt 'fn f(x: int64[4], y: int64[4]) { x[0] := y[0]; } fn main(): int64 { var h: H; f(h.a, h.a); return 0; }'
ab objekt 'fn f(x: int64[4], h: H) { x[0] := 1; } fn main(): int64 { var h: H; f(h.a, h); return 0; }'
# Aufrufformen (f64, Struct, Tupel, while-Bedingung), len/.len/Rechnung in der Funktion; wer
# p[i] nie zuweist, wird nicht zurueckkopiert (ein Schreiben ueber einen Alias bleibt).
cat > "$TMP/fo.lyx" <<'LYX'
type H = struct { a: int64[4]; };
type R = struct { a: int64; b: int64; };
fn len2(x: int64[4]) { PrintInt(len(x)); PrintInt(x.len); PrintInt(abs64(x[0] - 9)); }
fn abs64(v: int64): int64 { if (v < 0) { return 0 - v; } return v; }
fn ff(x: int64[4]): f64 { x[1] := 3; return 2.5; }
fn fs(x: int64[4]): R { x[2] := 4; var r: R; r.a := 6; r.b := 7; return r; }
fn ft(x: int64[4]): (int64, int64) { x[3] := 5; return (8, 9); }
var gh: C;
type C = class { a: int64[4]; };
fn liest(x: int64[4]): int64 { gh.a[0] := 77; return x[0]; }
fn main(): int64 {
  var h: H; h.a[0] := 1;
  len2(h.a); PrintLn(""c);
  var d: f64 := ff(h.a); PrintFloat(d); PrintInt(h.a[1]); PrintLn(""c);
  var r: R := fs(h.a); PrintInt(r.a); PrintInt(r.b); PrintInt(h.a[2]); PrintLn(""c);
  var p, q := ft(h.a); PrintInt(p); PrintInt(q); PrintInt(h.a[3]); PrintLn(""c);
  gh := new C();
  var i: int64 := 0; while (liest(h.a) == 1 && i < 3) { i += 1; } PrintInt(i); PrintLn(""c);
  var c: C := new C(); gh := c; c.a[0] := 1; var v: int64 := liest(c.a); PrintInt(v); PrintInt(c.a[0]); PrintLn(""c);
  return 0;
}
LYX
FO="$(printf '448\n2.5000003\n674\n895\n3\n177')"
for z in "x86_64 -" "arm64 ${QEMU_ARM64:-false}" "riscv64 ${QEMU_RISCV64:-false}"; do
  set -- $z; [ "$2" = - ] && q="" || q="$2"
  [ -n "$q" ] && ! command -v "$q" >/dev/null 2>&1 && { echo "SKIP $1"; continue; }
  if "$LYXC" "$TMP/fo.lyx" --target=$1 -o "$TMP/fo" >"$TMP/fo.err" 2>&1; then
    if [ -z "$q" ]; then got="$(ulimit -v 200000; "$TMP/fo" 2>&1)"; else got="$($q "$TMP/fo" 2>&1)"; fi
    if [ "$got" = "$FO" ]; then echo "PASS $1 Aufrufformen"; else echo "FAIL $1 Aufrufformen: $(echo "$got" | tr '\n' ' ')"; FAIL=1; fi
  else echo "FAIL $1 Aufrufformen bauen nicht: $(grep -m1 error "$TMP/fo.err")"; FAIL=1; fi
done
ab closure 'fn f(x: int64[4]) { var g := fn (): int64 { return x[0]; }; } fn main(): int64 { var h: H; f(h.a); return 0; }'
ab generisch 'fn f<T>(x: int64[4], v: T): int64 { return x[0]; } fn main(): int64 { var h: H; return f<int64>(h.a, 1); }'
ab adresse 'fn f(x: int64[4]): ^int64 { return @x[0]; } fn main(): int64 { var h: H; var p: ^int64 := f(h.a); return 0; }'
cat > "$TMP/ku.lyx" <<'LYX'
unit ku;
pub fn sum(x: int64[4]): int64 { x[1] := 7; return x[0] + x[1]; }
pub type C = class { a: int64[4]; fn G(): int64 { self.a[0] := 5; var r: int64 := sum(self.a); return r * 100 + self.a[1]; } };
LYX
printf 'import ku;\nfn main(): int64 { var c: C := new C(); PrintInt(c.G()); return 0; }\n' > "$TMP/ur.lyx"
for z in "x86_64 -" "arm64 ${QEMU_ARM64:-false}" "riscv64 ${QEMU_RISCV64:-false}"; do
  set -- $z; [ "$2" = - ] && q="" || q="$2"
  [ -n "$q" ] && ! command -v "$q" >/dev/null 2>&1 && continue
  if (cd "$TMP" && "$LYXC" --target=$1 ur.lyx -o ur) >"$TMP/ur.err" 2>&1; then
    got="$($q "$TMP/ur" 2>&1)"; [ "$got" = 1207 ] && echo "PASS $1 Uebergabe im Rumpf einer Unit" || { echo "FAIL $1 Unit-Rumpf: $got"; FAIL=1; }
  else echo "FAIL $1 Unit-Rumpf baut nicht: $(grep -m1 error "$TMP/ur.err")"; FAIL=1; fi
done
exit $FAIL
