#!/usr/bin/env bash
# tests/utype_ir_3894_test.sh -- #3894: Einheitentypen auf arm64/riscv64. Bis
# dahin lagen sie als Ganzzahl ohne Umrechnung (`Km` nach `M`: 2 statt 2000).
# Gemessen werden WERTE, x86-64 gegen beide IR-Ziele. Wo x86 selbst falsch
# rechnet (unaeres Minus, Zuweisung an Modulvariable, Startwert einer
# Modulvariablen/`con`), wird nur der IR-Wert verlangt -- der x86-Fehler ist
# kein Erwartungswert. Nicht umgesetzte Wege muessen laut abweisen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"; . "$ROOT/tests/lib/qemu.sh"; . "$ROOT/tests/lib/ir_ziele.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
H='dim L;
utype M: L = 1;
utype Km: L = 1000;'
gleich() { # name, quelle, erwartet, ziele
  printf '%s\n' "$H" "$2" > "$TMP/g.lyx"; ziele_lauf "$TMP/g.lyx"
  local z o
  for z in $4; do eval "o=\$OUT_$z"; o="$(echo $o)"
    [ "$o" = "$3" ] && pass "$z: $1" || fail "$z: $1 -- [$o] statt [$3]"; done
}
ALLE="x86 arm64 riscv64"; IR="arm64 riscv64"

gleich "Init, Zuweisung, as" 'fn main(): int64 { var a: Km := 2; var b: M := a; PrintLn(b as int64); b := a; PrintLn(b); var k: Km := 2500 as M; PrintLn(k); return 0; }' \
  "2000 2000.000000 2.500000" "$ALLE"
gleich "Binop und Vergleich" 'fn main(): int64 { var a: Km := 1; var b: M := 500; var c: M := b + a; PrintLn(c); var d: Km := a - b; PrintLn(d); if (b > a) { PrintLn("bad"); } else { PrintLn("ok"); } if (a == 1000 as M) { PrintLn("eq"); } return 0; }' \
  "1500.000000 0.500000 ok eq" "$ALLE"
gleich "Skalierung und +=" 'fn main(): int64 { var a: Km := 2; var b: M := 5; b += a; PrintLn(b); var c: M := a * 3; PrintLn(c); var h: M := a / 2; PrintLn(h); return 0; }' \
  "2005.000000 6000.000000 1000.000000" "$ALLE"
gleich "Feld, ^S, Array von Structs" 'type S = struct { d: M; e: Km; };
fn main(): int64 { var s: S; var a: Km := 2; s.d := a; PrintLn(s.d); s.e := s.d; PrintLn(s.e); var p: ^S := @s; p^.d := a; PrintLn(s.d); var v: [2]S; v[1].d := a; PrintLn(v[1].d); return 0; }' \
  "2000.000000 2.000000 2000.000000 2000.000000" "$ALLE"
gleich "abgeleitete Groesse" 'dim T; utype H: T = 3600; dim V = L / T; utype Mps: V = 1;
fn main(): int64 { var s: Km := 36; var t: H := 1; var v: Mps := s / t; PrintLn(v); return 0; }' "10.000000" "$ALLE"
gleich "unaeres Minus" 'fn main(): int64 { var a: Km := 2; var n: M := -a; PrintLn(n); return 0; }' "-2000.000000" "$IR"
gleich "Modulvariable und con" 'var g: M := 3; var k: Km := 2; var h: M := k; con C: Km := 2; var hc: M := C;
fn main(): int64 { PrintLn(g); PrintLn(h); g := k; PrintLn(g); g += k; PrintLn(g); PrintLn(hc); var m: M := C; PrintLn(m); return 0; }' \
  "3.000000 2000.000000 2000.000000 4000.000000 2000.000000 2000.000000" "$IR"

gleich "@redundant und verschachteltes Feld" 'type S = struct { d: M; }; type T = struct { s: S; };
fn main(): int64 { var t: T; var a: Km := 2; t.s.d := a; PrintLn(t.s.d); @redundant var m: M := a; PrintLn(m); return 0; }' "2000.000000 2000.000000" "$ALLE"

# Faktor 1: ein utype nimmt Ganzzahlausdruecke an und liegt als f64 -- an JEDER
# Stelle muss gewandelt werden (x86 laesst sie dort als Bitmuster, liest 0).
printf '%s\n' 'dim L; utype M: L = 1; fn calc(): int64 { return 7; }
type C = class { v: M; fn Create(x: M) { self.v := x; } virtual fn f(x: M) { PrintLn(x); } };
type D = class extends C { override fn f(x: M) { super.f(calc()); } };
fn g(x: M) { PrintLn(x); }
fn r(): M { return calc(); }
fn t(): (M, int64) { return (calc(), 1); }
fn main(): int64 { g(calc()); PrintLn(r()); var xs: [2]M; xs[0] := calc(); PrintLn(xs[0]); var a, b := t(); PrintLn(a);
  var c: C := new C(calc()); PrintLn(c.v); c.f(calc()); var d: C := new D(3); d.f(1); return 0; }' > "$TMP/f1.lyx"
ziele_lauf "$TMP/f1.lyx"
for z in $IR; do eval "o=\$OUT_$z"; w="7.000000 7.000000 7.000000 7.000000 7.000000 7.000000 7.000000"; [ "$(echo $o)" = "$w" ] && pass "$z: Faktor 1 mit Ganzzahlausdruck" || fail "$z: Faktor 1 [$(echo $o)]"; done

# Importierte utype, Struct und Klasse; std.units neben eigenem `V` und `<K>`.
mkdir -p "$TMP/u"
printf 'unit u.e5;\npub dim L;\npub utype M: L = 1;\npub utype Km: L = 1000;\n' > "$TMP/u/e5.lyx"
printf 'unit u.s5;\nimport u.e5;\npub type S = struct { d: M; };\npub type C = class { k: Km; };\n' > "$TMP/u/s5.lyx"
printf 'import u.e5;\nimport u.s5;\nfn main(): int64 { var a: Km := 2; var s: S; s.d := a; PrintLn(s.d); var c: C := new C(); c.k := s.d; PrintLn(c.k); var m: M := c.k; PrintLn(m); return 0; }\n' > "$TMP/i.lyx"
ziele_lauf "$TMP/i.lyx" --std-path="$ROOT" -I "$TMP"
for z in $ALLE; do eval "o=\$OUT_$z"; [ "$(echo $o)" = "2000.000000 2.000000 2000.000000" ] && pass "$z: importierte Einheiten am Feld" || fail "$z: importiert [$(echo $o)]"; done
printf 'import std.units;\ntype V = struct { x: int64; };\nfn id<K>(v: K): K { return v; }\nfn f(p: V): int64 { return p.x; }\nfn main(): int64 { var k: V; k.x := id<int64>(3); PrintLn(f(k)); return 0; }\n' > "$TMP/c.lyx"
ziele_lauf "$TMP/c.lyx" --std-path="$ROOT"
for z in $ALLE; do eval "o=\$OUT_$z"; [ "$(echo $o)" = 3 ] && pass "$z: eigener Typ verdeckt den utype-Namen" || fail "$z: Namenskollision [$(echo $o)]"; done

# Faktor 1 und ohne Einheiten: Parameter und Rueckgabe bleiben erlaubt.
printf '%s\n' 'dim L; utype M: L = 1; fn f(x: M): M { return x; } fn main(): int64 { var a: M := 2; PrintLn(f(a)); PrintLn(f(3)); return 0; }' > "$TMP/e.lyx"
ziele_lauf "$TMP/e.lyx"
for z in $ALLE; do eval "o=\$OUT_$z"; [ "$(echo $o)" = "2.000000 3.000000" ] && pass "$z: Faktor 1 ueber Parameter" || fail "$z: Faktor 1 [$(echo $o)]"; done

# range/wraps: Wert im Bereich, ausserhalb (Abbruch) und Umlauf.
W='dim G; utype P: G = 1 range 0..100; utype W: G = 1 wraps 0..99; fn z(v: int64): int64 { return v; }'
printf '%s\n' "$W" 'fn main(): int64 { var i: int64 := z(362); var w: W := i as W; PrintLn(w); w := z(0 - 1) as W; PrintLn(w); var q: W := 98; w := w + q; PrintLn(w); var a: int64 := z(100); var p: P := a as P; PrintLn(p); return 0; }' > "$TMP/w.lyx"
ziele_lauf "$TMP/w.lyx"
for z in $ALLE; do eval "o=\$OUT_$z"; [ "$(echo $o)" = "62.000000 99.000000 97.000000 100.000000" ] && pass "$z: wraps und Grenzwert" || fail "$z: wraps [$(echo $o)]"; done
printf '%s\n' "$W" 'type S = struct { p: P; };' 'fn main(): int64 { var s: S; var a: int64 := z(101); s.p := a as P; PrintLn("weiter"); return 0; }' > "$TMP/r.lyx"
for t in arm64 riscv64; do
  q="$QEMU_ARM64"; [ $t = riscv64 ] && q="$QEMU_RISCV64"
  "$LYXC" "$TMP/r.lyx" --target=$t -o "$TMP/r.$t" > "$TMP/l" 2>&1; o="$("$q" "$TMP/r.$t" 2>&1)"; rc=$?
  [ $rc != 0 ] && echo "$o" | grep >/dev/null -c "unit value out of range" && ! echo "$o" | grep >/dev/null -c weiter && pass "$t: range bricht ab" || fail "$t: range rc $rc [$o]"
done

# Nicht umgesetzt: laut, kein Erzeugnis.
laut() { # name, quelle
  printf '%s\n' "$H" "$2" > "$TMP/n.lyx"; local t
  for t in $IR; do
    rm -f "$TMP/n.$t"; "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -I "$TMP" --target=$t -o "$TMP/n.$t" > "$TMP/l" 2>&1; rc=$?
    [ $rc != 0 ] && grep -q "#3894" "$TMP/l" && [ ! -e "$TMP/n.$t" ] && pass "$t weist ab: $1" || fail "$t: $1 rc $rc"
  done
}
laut "Parameter" 'fn f(x: M): int64 { return x as int64; } fn main(): int64 { var a: Km := 2; return f(a); }'
laut "Rueckgabe" 'fn f(): M { var a: Km := 2; return a; } fn main(): int64 { var m: M := f(); return 0; }'
laut "Array-Element" 'fn main(): int64 { var a: Km := 2; var xs: [3]M; xs[0] := a; return 0; }'
laut "Tupel" 'fn f(): (M, int64) { var a: Km := 2; return (a, 1); } fn main(): int64 { var p, q := f(); return 0; }'
laut "Typargument" 'fn id<T>(x: T): T { return x; } fn main(): int64 { var a: Km := 2; var m: M := id<Km>(a); return 0; }'
laut "Alias auf utype" 'type K2 = Km; fn main(): int64 { var a: K2 := 2; return 0; }'
laut "match-Wert unbekannter Art" 'fn main(): int64 { var i: int64 := 1; var n: M := match i { case 1 => 2.5 case _ => 1.5 }; return 0; }'
laut "Einheit durch Builtin verloren" 'fn main(): int64 { var a: Km := 2; var m: M := fAbs(a); return 0; }'
mkdir -p "$TMP/u"
printf 'unit u.einh;\npub dim L;\npub utype M: L = 1;\npub utype Km: L = 1000;\n' > "$TMP/u/einh.lyx"
printf 'unit u.glob;\nimport u.einh;\npub var gm: Km := 2;\n' > "$TMP/u/glob.lyx"
printf 'import u.glob;\nfn main(): int64 { var m: M := gm; return 0; }\n' > "$TMP/n.lyx"
for t in $IR; do
  "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -I "$TMP" --target=$t -o "$TMP/ng.$t" > "$TMP/l" 2>&1; rc=$?
  [ $rc != 0 ] && grep -q "#3894" "$TMP/l" && pass "$t weist ab: importierte utype-Modulvariable" || fail "$t: importierte Modulvariable rc $rc"
done
# wasm32: Umrechnung am Rueckgabewert (FloatToStr gibt es dort nicht).
NODE="$(command -v node || command -v nodejs)"
[ -n "$NODE" ] || { echo "FAIL node fehlt -- NICHT gemessen"; exit 1; }
printf '%s\n' "$H" 'utype W: L = 1 wraps 0..99;' 'var g: Km := 2;' 'fn main(): int64 { var a: Km := 2; var b: M := a; var c: M := g + b; var i: int64 := 362; var w: W := i as W; return (c as int64) + (w as int64); }' > "$TMP/ws.lyx"
"$LYXC" "$TMP/ws.lyx" --std-path="$ROOT" --target=wasm32 -o "$TMP/ws.wasm" > "$TMP/l" 2>&1
o="$(cd "$TMP" && "$NODE" -e 'const m=new WebAssembly.Module(require("fs").readFileSync("ws.wasm"));console.log(String(new WebAssembly.Instance(m,{env:{write(){},random(){return 0},exit(){}}}).exports.main()))' 2>&1)"
[ "$o" = 4062 ] && pass "wasm32: Umrechnung + wraps (4062)" || fail "wasm32: [$o]"

[ "$FAIL" = 0 ] && echo "ALL PASS" && exit 0; exit 1
