#!/usr/bin/env bash
# tests/zeiger_2813_test.sh -- `^T`, `p^`, `p^ := v` (#2813/#2837). Geprueft wird die
# WIRKUNG (gelesene/geschriebene Werte) auf x86-64 und, falls qemu da ist, arm64 und
# riscv64; dazu je jede abgelehnte Form mit ihrer Meldung.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/zlib_z.lyx" <<'LYX'
unit zlib_z;
pub fn Verdopple(p: ^int32) { p^ := p^ * 2; }
LYX
cat > "$TMP/p.lyx" <<'LYX'
import src.std.io;
import zlib_z;
type Reg = packed struct { status: int8; ctrl: int32; };
var g: int64 := 7;
fn setze(z: ^int64, v: int64) { z^ := v; }
fn gib(z: ^int64): ^int64 { return z; }
// `p` ist hier eine Zahl: `^` bleibt XOR, obwohl `p` anderswo Zeiger ist.
fn xo(p: int64): int64 { return p ^ 3; }
fn main(): int64 {
  var x: int64 := 5;
  var p: ^int64 := @x;
  var y: int64 := p^;
  p^ := 42;
  PrintInt(y); PrintInt(x); PrintLn("");
  setze(p, 43); PrintInt(x); PrintLn("");
  var pp: ^^int64 := @p;
  pp^^ := 44; PrintInt(x); PrintInt(pp^^); PrintLn("");
  var pg: ^int64 := @g;
  pg^ := pg^ + 1; PrintInt(g); PrintLn("");
  var r: Reg; r.status := 1; r.ctrl := 77;
  var pr: ^Reg := @r;
  pr^.ctrl := 99; PrintInt(r.ctrl); PrintInt(pr^.status); PrintLn("");
  var buf: int64 := 0 - 1;
  var b8: ^int8 := (@buf) as ^int8;
  b8^ := 5; PrintInt(buf); PrintLn("");
  PrintInt(b8^); PrintLn("");
  var u8p: ^uint8 := b8 as ^uint8; var i8p: ^i8 := b8 as ^i8;
  u8p^ := 200; PrintInt(u8p^); PrintInt(i8p^); PrintLn("");
  var s: pchar := "hallo";
  var ps: ^pchar := @s;
  PrintLn(ps^);
  var n: ^int64 := null;
  if (n == null) { PrintLn("null"); }
  if (n != p) { PrintLn("ne"); }
  var v: ^void := p;
  var q: ^int64 := v;
  PrintInt(q^); PrintLn("");
  var gp: ^int64 := gib(p); PrintInt(gp^); PrintLn("");
  PrintInt((p as int64) - ((@x) as int64)); PrintLn("");
  var m: int64 := 6; var k: int64 := 3;
  PrintInt(m ^ k); PrintInt(m ^ (0-1)); PrintInt(xo(5)); PrintLn("");
  var w: int64 := 0 - 1;
  var w32: ^int32 := (@w) as ^int32;
  w32^ := 21;
  Verdopple(w32);
  PrintInt(w32^); PrintLn("");
  return 0;
}
LYX
WANT="542 43 4444 8 991 -251 5 200-56 hallo null ne 44 44 0 5-76 42 "
for name in werte-linux werte-linux-arm64 werte-linux-riscv64; do
  t=${name#werte-}
  q=""
  [ $t = linux-arm64 ] && q=${QEMU_ARM64:-qemu-fehlt}
  [ $t = linux-riscv64 ] && q=${QEMU_RISCV64:-qemu-fehlt}
  [ -n "$q" ] && ! command -v $q >/dev/null && { echo "SKIP $t: $q fehlt"; continue; }
  if ! "$LYXC" --std-path="$ROOT" -I "$TMP" --target=$t "$TMP/p.lyx" -o "$TMP/p.$t" >"$TMP/p.err" 2>&1; then no "$name" "$(grep -h error "$TMP/p.err" | head -1)"; continue; fi
  got="$($q "$TMP/p.$t" | tr '\n' ' ')"
  [ "$got" = "$WANT" ] && ok "$name" || no "$name" "got='$got'"
done

# null dereferenzieren bricht ab, liefert keinen Wert
printf 'fn main(): int64 { var p: ^int64 := null; PrintInt(p^); return 0; }\n' > "$TMP/u.lyx"
if "$LYXC" --std-path="$ROOT" --runtime-checks "$TMP/u.lyx" -o "$TMP/u" >"$TMP/u.err" 2>&1; then
  out="$("$TMP/u" 2>/dev/null)"; rc=$?
  { [ $rc -ne 0 ] && [ -z "$out" ]; } && ok null-deref-bricht-ab || no null-deref-bricht-ab "rc=$rc out=$out"
else no null-deref-bricht-ab "uebersetzt nicht"; fi

# `@` auf Felder/Elemente/p^, `p^` auf Feld/Aufruf/Element, ^f32/^f64.
cat > "$TMP/w.lyx" <<'LYX'
import src.std.io;
type In = struct { x: int64; y: int32; };
type S = struct { a: int64; f: f64; g: f32; b: int32; c: int32; in1: In; z: ^int64; };
type C = class { k: int64; };
var gs: S;
var gz: int64 := 70;
var ga: int64[3];
var gd: array<int64> := [];
fn par(a: int64[]) { var p: ^int64 := @a[1]; p^ := 21; }
fn gib(p: ^int64): ^int64 { return p; }
fn main(): int64 {
  var s: S; s.a := 1; s.b := 2; s.c := 3; s.in1.x := 4;
  var p: ^int64 := @s.a; p^ := 9; PrintInt(s.a); PrintInt(p^); PrintLn("");
  var pb: ^int32 := @s.b; pb^ := 22; PrintInt(s.b); PrintInt(s.c); PrintLn("");
  var pi: ^int64 := @s.in1.x; pi^ := 44; PrintInt(s.in1.x);
  var pin: ^In := @s.in1; pin^.x := 45; PrintInt(s.in1.x); PrintLn("");
  var pg: ^int64 := @gs.a; pg^ := 33; PrintInt(gs.a);
  var c: C := new C(); var pk: ^int64 := @c.k; pk^ := 12; PrintInt(c.k);
  var ck: ^C := c as ^C; var pk2: ^int64 := @ck^.k; pk2^ := 13; PrintInt(c.k); PrintLn("");
  var arr: int64[4]; arr[0] := 10; arr[1] := 11; arr[2] := 12;
  var i: int64 := 1; var pa: ^int64 := @arr[i]; pa^ := 111;
  PrintInt(arr[0]); PrintInt(arr[1]); PrintInt(arr[2]); PrintLn("");
  var pp: ^int64 := @p^; PrintInt(pp^);
  s.z := @gz; PrintInt(s.z^); s.z^ := 71; PrintInt(gz); PrintLn("");
  PrintInt(gib(p)^); gib(p)^ := 6; PrintInt(s.a);
  var ap: array<^int64> := []; push(ap, @gz); ap[0]^ := 72; PrintInt(gz); PrintInt(ap[0]^); PrintLn("");
  var d: f64 := 1.5; var pd: ^f64 := @d; PrintInt((pd^ * 2.0) as int64);
  pd^ := 2.5; PrintInt((d * 2.0) as int64); pd^ := 0 - 4; PrintInt(d as int64); pd^ := 7; PrintInt(d as int64); PrintLn("");
  var pf: ^f64 := @s.f; pf^ := 3.25; PrintInt((s.f * 4.0) as int64);
  var q1: ^int64 := @ga[2]; q1^ := 8; PrintInt(ga[2]); push(gd, 1); push(gd, 2); var q2: ^int64 := @gd[1]; q2^ := 6; PrintInt(gd[1]);
  var px: int64[3]; par(px); PrintInt(px[1]); var m3: [3]int64; var q3: ^int64 := @m3[1]; q3^ := 4; PrintInt(m3[1]); PrintLn("");
  var p4: ^f32 := @s.g; p4^ := 0.5; PrintInt((s.g * 4.0) as int64); PrintInt((p4^ * 8.0) as int64); PrintInt(s.b); PrintLn("");
  return 0;
}
LYX
WANTW="99 223 4445 331213 1011112 97071 967272 35-47 1386214 2422 "
for t in linux linux-arm64 linux-riscv64; do
  q=""
  [ $t = linux-arm64 ] && q=${QEMU_ARM64:-qemu-fehlt}
  [ $t = linux-riscv64 ] && q=${QEMU_RISCV64:-qemu-fehlt}
  [ -n "$q" ] && ! command -v $q >/dev/null && { echo "SKIP wege $t: $q fehlt"; continue; }
  if ! "$LYXC" --std-path="$ROOT" --target=$t "$TMP/w.lyx" -o "$TMP/w.$t" >"$TMP/w.err" 2>&1; then no "wege-$t" "$(grep -h error "$TMP/w.err" | head -1)"; continue; fi
  got="$($q "$TMP/w.$t" | tr '\n' ' ')"
  [ "$got" = "$WANTW" ] && ok "wege-$t" || no "wege-$t" "got='$got'"
done

# @np^.feld auf null: --runtime-checks bricht auf jedem Ziel ab (kein 0+Offset).
printf 'type H = struct { q: int64; };\nfn main(): int64 { var np: ^H := null; var p: ^int64 := @np^.q; return 0; }\n' > "$TMP/nn.lyx"
for t in linux linux-arm64; do
  q=""; [ $t = linux-arm64 ] && q=${QEMU_ARM64:-qemu-fehlt}
  [ -n "$q" ] && ! command -v $q >/dev/null && { echo "SKIP at-null $t"; continue; }
  if "$LYXC" --std-path="$ROOT" --target=$t --runtime-checks "$TMP/nn.lyx" -o "$TMP/nn" >"$TMP/nn.err" 2>&1; then
    out="$($q "$TMP/nn" 2>&1)"; grep -q "null pointer" <<<"$out" && ok at-null-$t || no at-null-$t "$out"
  else no at-null-$t "uebersetzt nicht"; fi
done

# FA-9: p^ unter @wcet und @capabilities([]); @a[i] unterliegt @bounds_check.
cat > "$TMP/f9.lyx" <<'LYX'
import src.std.io;
@wcet(1)
fn w(p: ^int64): int64 { p^ := p^ + 1; return p^; }
@capabilities([])
fn c(p: ^int64): int64 { var a: int64[2]; var q: ^int64 := @a[1]; q^ := 3; return p^ + a[1]; }
fn main(): int64 { var x: int64 := 1; PrintInt(w(@x)); PrintInt(c(@x)); return 0; }
LYX
if "$LYXC" --std-path="$ROOT" "$TMP/f9.lyx" -o "$TMP/f9" >"$TMP/f9.err" 2>&1 && [ "$("$TMP/f9")" = "25" ]; then ok fa9-wcet-caps
else no fa9-wcet-caps "$(grep -h error "$TMP/f9.err" | head -1)"; fi
printf '@bounds_check(true)\nfn main(): int64 { var a: int64[2]; var i: int64 := 2; var p: ^int64 := @a[i]; return 0; }\n' > "$TMP/b.lyx"
if "$LYXC" --std-path="$ROOT" "$TMP/b.lyx" -o "$TMP/b" >"$TMP/b.err" 2>&1; then
  out="$("$TMP/b" 2>&1)"; rc=$?
  { [ $rc -ne 0 ] && grep -q "out of bounds" <<<"$out"; } && ok fa9-bounds || no fa9-bounds "rc=$rc $out"
else no fa9-bounds "uebersetzt nicht"; fi

# `.lyu`-Rundlauf von ^T in Signaturen (Quelle entfernt, arm64 nimmt den IR aus der .lyu).
mkdir "$TMP/lu"
cat > "$TMP/lu/zu.lyx" <<'LYX'
unit zu;
pub fn hole(p: ^int32): int64 { return p^; }
pub fn gib(p: ^int64): ^int64 { return p; }
LYX
( cd "$TMP/lu" && "$LYXC" zu.lyx --std-path="$ROOT" --compile-unit --target=linux-arm64 -o zu.lyu >lu.log 2>&1 ) && rm "$TMP/lu/zu.lyx" || no lyu-bau "$(grep -h error "$TMP/lu/lu.log" | head -1)"
printf 'import src.std.io;\nimport zu;\nfn main(): int64 { var x: int64 := 7; var p: ^int64 := gib(@x); PrintInt(p^); var a: ^int32 := (@x) as ^int32; PrintInt(hole(a)); return 0; }\n' > "$TMP/lu/ok.lyx"
printf 'import zu;\nfn main(): int64 { var x: int64 := 1; return hole(x); }\n' > "$TMP/lu/nein.lyx"
if "$LYXC" "$TMP/lu/ok.lyx" --std-path="$ROOT" -I "$TMP/lu" --target=linux-arm64 -o "$TMP/lu/ok" >"$TMP/lu/ok.err" 2>&1; then
  if command -v ${QEMU_ARM64:-qemu-fehlt} >/dev/null; then
    [ "$(${QEMU_ARM64} "$TMP/lu/ok")" = "77" ] && ok lyu-rundlauf || no lyu-rundlauf "falscher Wert"
  else ok lyu-uebersetzt; fi
else no lyu-rundlauf "$(grep -h error "$TMP/lu/ok.err" | head -1)"; fi
if "$LYXC" "$TMP/lu/nein.lyx" --std-path="$ROOT" -I "$TMP/lu" --target=linux-arm64 -o "$TMP/lu/nein" >"$TMP/lu/nein.err" 2>&1; then no lyu-int-in-zeiger "ohne Fehler"
else grep -q "falschem Typ" "$TMP/lu/nein.err" && ok lyu-int-in-zeiger || no lyu-int-in-zeiger "$(grep -h error "$TMP/lu/nein.err" | head -1)"; fi

# nein NAME RUMPF MELDUNG
nein() {
  printf 'type S = struct { a: int64; };\ntype H = class { z: ^int64; };\ntype U = class extends H { };\ntype A = H;\nfn mk(): S { var s: S; return s; }\nfn f(p: ^int64) {}\nfn main(): int64 {\n var x: int64 := 1; var y: int32 := 1; var p: ^int64 := @x;\n %s\n return 0; }\n' "$2" > "$TMP/n.lyx"
  if "$LYXC" --std-path="$ROOT" "$TMP/n.lyx" -o "$TMP/n.bin" >"$TMP/n.err" 2>&1; then no "$1" "ohne Fehler"; return; fi
  grep -q -- "$3" "$TMP/n.err" && ok "$1" || no "$1" "keine Meldung '$3': $(grep -h error "$TMP/n.err" | head -2)"
}
nein int-in-zeiger        'var q: ^int64 := x;'                  'Zeigertyp passt nicht'
nein zeiger-in-int        'var n: int64 := p;'                   'int64 erwartet, Zeiger'
nein falsches-ziel        'var q: ^int32 := p;'                  'Zeigertyp passt nicht'
nein falsches-at          'var q: ^int32 := @x;'                 'Zeigertyp passt nicht'
nein at-schmal            'var q: ^int32 := @y;'                 'schmalen Skalar'
nein zuweisung            'p := x;'                              'erwartet, int64\|Zeigertyp passt nicht'
nein argument             'f(x);'                                'Zeiger erwartet\|Zeigertyp passt nicht'
nein speichern-typ        'p^ := "abc";'                         'Zuweisung an p'
nein at-literal           'var q: ^int64 := @42;'                'Zeigertyp passt nicht'
nein deref-kein-zeiger    'var z: int64 := x^;'                  'kein Zeiger sichtbar'
nein arithmetik           'var q: int64 := p + 1;'               'nur == und'
nein kleiner              'if (p < p) {}'                        'nur == und'
nein feld-ohne-dach       'var s: ^S := null; s.a := 1;'         'keine Felder'
nein index                'var z: int64 := p[0];'                'keine Felder'
nein verbund              'p^ += 1;'                             'nicht umgesetzt'
nein struct-kopie         'var s: ^S := null; var t: S := s^;'   'nur Feldzugriff'
nein void-deref           'var v: ^void := p; var z: int64 := v^;' 'nicht dereferenzierbar'
# #2813/#2837 zweite Runde
nein gleitkomma-aus-int   'var d: f64 := 1.0; var v: ^f64 := @d; v^ := x;'  'f64 erwartet, int64'
nein cast-zeiger-f64      'var z: f64 := p as f64;'             'Cast zwischen'
nein cast-zeiger-bool     'var z: bool := p as bool;'           'Cast zwischen'
nein cast-f64-zeiger      'var d: f64 := 1.0; var q: ^int64 := d as ^int64;'   'Cast zwischen'
nein at-rechnung          'var q: ^int64 := @(x + 1);'          'verlangt einen Namen'
nein at-schmales-element  'var a: int32[2]; var q: ^int32 := @a[0];'          'nur auf einem Array-Namen'
nein at-f32-local         'var g: f32 := 1.0; var q: ^f32 := @g;'             'schmalen Skalar'
nein at-klasse            'var h: H := new H(); var q: ^H := @h;'             'Adresse des Verweises'
nein at-feld-falsch       'var s: S; var q: ^int32 := @s.a;'    'Zeigertyp passt nicht'
nein at-zwischenwert      'var q: ^int64 := @mk().a;'        'Zwischenwert'
nein at-literal-feld      'var q: ^int64 := @S { a: 1 }.a;'  'Zwischenwert'
nein at-unterklasse       'var o: U := new U(); var q: ^U := @o;'   'Adresse des Verweises'
nein at-klassenalias      'var o: A := new H(); var q: ^A := @o;'   'Adresse des Verweises'
nein at-ohne-klammer-as   'var n: int64 := @x as int64;'        'expected expression'
nein as-fragend           'var z: S := p as? S;'                 'ohne Klassenziel'
nein is-zeiger            'if (p is S) {}'                       'ohne Klassenziel'
nein unbekanntes-ziel     'var v: ^Nichts := null;'              'unknown type'
nein array-ziel           'var v: ^int64[] := null;'             'einfacher Typname'

nein feld-zuweisung       'var s: H := new H(); s.z := x;'      'Zeigertyp passt nicht'
nein rueckgabe            '} fn g(n: int64): ^int64 { return n;' 'Zeigertyp passt nicht'

echo "zeiger_2813: $PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
