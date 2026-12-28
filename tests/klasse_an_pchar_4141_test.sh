#!/usr/bin/env bash
# tests/klasse_an_pchar_4141_test.sh — #4141.
#
# Ein Klassenwert an einem pchar-Parameter wurde nur gemeldet, wenn er aus einer
# Variablen oder einem freien Aufruf kam; Feld, Index, Cast, Property,
# Methodenergebnis und `new` gingen still durch. Beide Seiten: jede Herkunft
# wird abgewiesen, pchar aus denselben Herkuenften bleibt erlaubt.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

cat > "$TMP/lib.lyx" <<'E'
unit lib;
pub type LB = class { A: int64; };
pub type LC = class { T: LB; };
pub fn lf(s: pchar): void { }
pub fn lmk(): LB { return new LB(); }
pub type LP = class { F: LB; property P: LB read F; fn G(): LB { return self.F; } };
pub type LM = class { fn m(s: pchar): void { } };
E
hdr='import lib;
type B = class { A: int64; };
type C = class { T: B; D: C; S: pchar; F: B; property P: B read F; property Q: pchar read S; fn G(): B { return self.T; } };
type M = class { fn m(s: pchar): void { } static fn st(s: pchar): void { } };
type N = class { fn Create(s: pchar) { } };
type AL = pchar;
fn f(s: pchar): void { }
fn mk(): B { return new B(); }
fn mkp(): pchar { return "x"; }'
run() { # soll (rot|gruen), anweisung
  printf '%s\nfn main(): int64 {\n var c: C := new C(); c.T := new B(); c.D := c; var v: B := new B(); var a: array[B] := [new B()]; var m: M := new M(); var lc: LC := new LC(); var lm: LM := new LM(); var fp: fn(pchar): void := f; var av: AL := "y"; var pa: array[pchar] := ["z"];\n %s\n return 0;\n}\n' "$hdr" "$2" > "$TMP/p.lyx"
  local ist=gruen
  if ! "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/p" >"$TMP/log" 2>&1; then
    ist="anderer Fehler: $(grep -m1 '^sema\|^error\|^lyxc:' "$TMP/log")"
    grep -q 'pchar erwartet, Struct/Klasse gegeben' "$TMP/log" && ist=rot
  fi
  if [ "$ist" = "$1" ]; then echo "PASS $1 $2"; PASS=$((PASS+1)); else echo "FAIL $2: $ist"; FAIL=$((FAIL+1)); fi
}
run rot 'f(v);'
run rot 'f(c.T);'
run rot 'f(c.D.T);'
run rot 'f(mk());'
run rot 'f(c.G());'
run rot 'f(a[0]);'
run rot 'f(v as B);'
run rot 'f(c.T as B);'
run rot 'f(c.P);'
run rot 'f(new B());'
run rot 'var w := c.T; f(w);'
run rot 'f(lc.T);'
run rot 'm.m(v);'
run rot 'm.m(c.T);'
run rot 'M.st(c.T);'
run rot 'var m2 := new N(c.T);'
run rot 'f(lmk());'
run rot 'var p := new LP(); f(p.P);'
run rot 'var p := new LP(); f(p.G());'
run rot 'lf(v);'
run rot 'lf(c.T);'
run rot 'lm.m(c.T);'
run rot 'fp(c.T);'
run gruen 'f(c.S);'
run gruen 'f(c.Q);'
run gruen 'f(c.D.S);'
run gruen 'f(mkp());'
run gruen 'f(pa[0]);'
run gruen 'f(c.T as pchar);'
run gruen 'f(v as pchar);'
run gruen 'f(0);'
run gruen 'f(av);'
run gruen 'lf(c.S);'
run gruen 'm.m(c.S); lm.m(c.S); fp(c.S);'
# #4149: dieselbe Regel ohne Aufruf -- Initialisierung, Zuweisung, Feld, Element.
run rot 'var p: pchar := c.T;'
run rot 'var p: pchar := a[0];'
run rot 'var p: pchar := "x"; p := v;'
run rot 'var p: pchar := "x"; p := c.T;'
run rot 'c.S := c.T;'
run rot 'pa[0] := c.T;'
run gruen 'var p: pchar := c.S; p := c.D.S; c.S := p; pa[0] := c.S;'
printf '%s\nfn r(c: C): pchar { return c.T; }\nfn main(): int64 { return 0; }\n' "$hdr" > "$TMP/r.lyx"
if ! "$LYXC" "$TMP/r.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/r" >"$TMP/log" 2>&1 && grep -q 'pchar erwartet, Struct/Klasse gegeben' "$TMP/log"; then echo "PASS rot return c.T"; PASS=$((PASS+1)); else echo "FAIL return c.T"; FAIL=$((FAIL+1)); fi
# `self` braucht eine eigene Datei: der Fehler steht in der Klasse, nicht in main.
printf 'fn f(s: pchar): void { }\ntype R = class { fn go(): void { f(self); } };\nfn main(): int64 { return 0; }\n' > "$TMP/s.lyx"
if ! "$LYXC" "$TMP/s.lyx" --std-path="$ROOT" -o "$TMP/s" >"$TMP/log" 2>&1 && grep -q 'pchar erwartet, Struct/Klasse gegeben' "$TMP/log"; then echo "PASS rot f(self)"; PASS=$((PASS+1)); else echo "FAIL f(self)"; FAIL=$((FAIL+1)); fi
echo "=== $PASS PASS, $FAIL FAIL ==="
[ $FAIL -eq 0 ]
