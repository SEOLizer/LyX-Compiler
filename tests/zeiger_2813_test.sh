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

# nein NAME RUMPF MELDUNG
nein() {
  printf 'type S = struct { a: int64; };\ntype H = class { z: ^int64; };\nfn f(p: ^int64) {}\nfn main(): int64 {\n var x: int64 := 1; var y: int32 := 1; var p: ^int64 := @x;\n %s\n return 0; }\n' "$2" > "$TMP/n.lyx"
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
nein float-ziel           'var v: ^f64 := null; var z: f64 := v^;' 'nicht dereferenzierbar'
nein as-fragend           'var z: S := p as? S;'                 'nicht umgesetzt'
nein is-zeiger            'if (p is S) {}'                       'nicht umgesetzt'
nein unbekanntes-ziel     'var v: ^Nichts := null;'              'unknown type'
nein array-ziel           'var v: ^int64[4] := null;'            'einfacher Typname'

nein feld-zuweisung       'var s: H := new H(); s.z := x;'      'Zeigertyp passt nicht'
nein rueckgabe            '} fn g(n: int64): ^int64 { return n;' 'Zeigertyp passt nicht'

echo "zeiger_2813: $PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
