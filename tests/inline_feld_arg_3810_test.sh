#!/usr/bin/env bash
# tests/inline_feld_arg_3810_test.sh -- #3810: ein inline liegendes Array-Feld (`h.a`) als
# Argument fuer einen Array-Parameter. Der Parameter erwartet den {cap,len}-Kopf eines
# eigenen Arrays; das Feld hat keinen. Vorher: feste Form (`int64[4]`, `[4]int64`)
# uebersetzte und endete mit SIGSEGV (rc 139); `array<T>` wurde schon abgewiesen.
# Feste Felder werden laut abgewiesen (auch als Methodenargument, vorher SIGSEGV).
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
nein f1 'int64[4]'
nein f2 '[4]int64'
nein f3 'array<int64>'
printf 'fn sum(x: int64[4]): int64 { return x[0] + x[1]; }\nfn main(): int64 { var a: int64[4]; a[0] := 1; a[1] := 2; PrintInt(sum(a)); return 0; }\n' > "$TMP/ok.lyx"
"$LYXC" "$TMP/ok.lyx" -o "$TMP/ok" >/dev/null 2>&1 || { echo "FAIL lokales Array: uebersetzt nicht"; FAIL=1; }
got="$("$TMP/ok" 2>&1)"
if [ "$got" = 3 ]; then echo "PASS lokales Array als Argument"; else echo "FAIL lokales Array: '$got'"; FAIL=1; fi
printf '%s\ntype C = class { fn s(x: int64[4]): int64 { return x[0]; } };\nfn main(): int64 { var h: H; var c: C := new C(); return c.s(h.a); }\n' "$H" > "$TMP/m.lyx"
if ! "$LYXC" "$TMP/m.lyx" -o "$TMP/m" >/dev/null 2>"$TMP/m.err" && grep -q "Feld als Argument fuer einen Array-Parameter" "$TMP/m.err"; then echo "PASS Methode: festes Feld abgewiesen"; else echo "FAIL Methode: festes Feld angenommen"; FAIL=1; fi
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
exit $FAIL
