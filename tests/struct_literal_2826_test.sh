#!/usr/bin/env bash
# tests/struct_literal_2826_test.sh -- #2826: `T { f: e }` als Wertausdruck.
# Weg: Werte je Feld (auch narrow, packed, verschachtelt, f64, pchar), Null fuer
# weggelassene Felder auf verschmutztem Stack und je Schleifendurchlauf, Auswertung
# in Schreibreihenfolge, je Ziel (x86-64, arm64/riscv64 unter qemu); dazu die
# Abweisungen. Vor dem Fix: "expected expression" an jeder Stelle.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/lit.lyx" <<'LYX'
import std.io;
type In = struct { x: int64; y: int8; };
type P = struct { t: int64; f: f64; s: pchar; n: int8; inner: In; };
type K = packed struct { a: int8; b: int32; c: int8; };
var gZ: int64 := 0;
fn nx(): int64 { gZ := gZ + 1; return gZ; }
fn mk(): P { return P { t: 3, s: "ret"c }; }
fn sum(a: In, b: In): int64 { a.x := a.x + 100; return (a.x - 100) * 10 + b.x; }
fn dirty() { var a: P; a.t := 77; a.n := 5; a.f := 9.0; a.s := "junk"c; a.inner.x := 55; }
fn loopq(): int64 {
  var acc: int64 := 0;
  var i: int64 := 0;
  while (i < 3) {
    var q: P := P { t: i };
    acc := acc * 10 + q.inner.x + q.n + q.t;
    q.n := 4; q.inner.x := 2;
    i += 1;
  }
  return acc;
}
fn main(): int64 {
  dirty();
  var p: P := P { t: 1, f: 2, inner: In { x: 4, y: -3 } };
  PrintInt(p.t); PrintStr(" "c); PrintInt(p.f as int64); PrintStr(" "c); PrintInt(p.n); PrintStr(" "c); PrintInt(p.inner.x); PrintStr(" "c); PrintInt(p.inner.y); PrintStrLn(""c);
  var r: P := mk();
  PrintInt(r.t); PrintStr(r.s); PrintStrLn(""c);
  var q := P { t: 8 };
  var q2: P := q;
  q2.t := 9;
  PrintInt(q.t); PrintStrLn(""c);
  p := P { t: p.t + 40, n: p.t };
  PrintInt(p.t); PrintStr(" "c); PrintInt(p.n); PrintStr(" "c); PrintInt(p.inner.x); PrintStrLn(""c);
  PrintInt(sum(In { x: nx() }, In { x: nx() })); PrintStrLn(""c);
  gZ := 0;
  PrintInt(sum(In { x: nx() }, In { x: nx() })); PrintStrLn(""c);
  var k: K := K { c: 3, a: 1, b: 70000 };
  PrintInt(k.a); PrintStr(" "c); PrintInt(k.b); PrintStr(" "c); PrintInt(k.c); PrintStrLn(""c);
  PrintInt(In { x: 6 }.x); PrintStrLn(""c);
  PrintInt(loopq()); PrintStrLn(""c);
  var e: In := In {};
  PrintInt(e.x + e.y); PrintStrLn(""c);
  var flag: bool := true;
  if flag { PrintStrLn("block"c); }
  if (flag) {}
  return 0;
}
LYX
cat > "$TMP/glob.lyx" <<'LYX'
import std.io;
type I = struct { x: int64; };
type P = struct { t: int64; s: pchar; inner: I; };
var G: P := P { t: 1, s: "gs"c, inner: I { x: 7 } };
var H := P { t: 2 };
fn main(): int64 { PrintInt(G.t); PrintStr(G.s); PrintInt(G.inner.x); PrintInt(H.t); PrintInt(P { t: 5 }.t); PrintStrLn(""c); return 0; }
LYX
EXP_lit=$'1 2 0 4 -3\n3ret\n8\n41 1 0\n12\n12\n1 70000 3\n6\n12\n0\nblock'
EXP_glob='1gs725'

lauf() { # name, ziel, qemu
  local args=(); [ -n "$2" ] && args=(--target="$2")
  if ! "$LYXC" "$TMP/$1.lyx" --std-path="$ROOT" "${args[@]}" -o "$TMP/$1.bin" >"$TMP/c.log" 2>&1; then
    no "$1 ${2:-x86-64}" "uebersetzt nicht: $(grep -i error "$TMP/c.log" | head -1)"; return; fi
  local got exp="EXP_$1"; got="$(timeout 10 $3 "$TMP/$1.bin" 2>&1)"
  if [ "$got" = "${!exp}" ]; then ok "$1 ${2:-x86-64}"; else no "$1 ${2:-x86-64}" "'$got'"; fi
}
for p in lit glob; do
  lauf $p "" ""
  for z in arm64:${QEMU_ARM64:-qemu-fehlt} riscv64:${QEMU_RISCV64:-qemu-fehlt}; do
    if command -v "${z#*:}" >/dev/null; then lauf $p "${z%:*}" "${z#*:}"; else echo "SKIP $p ${z%:*}: kein ${z#*:}"; fi
  done
done

HDR='type P = struct { t: int64; s: pchar; };
type F = struct { f: f64; };
type K = int64 range 0..100;
type R = struct { r: K; };
type C = class { t: int64; };'
weist() { # name, anweisung, meldung
  printf '%s\nfn main(): int64 { %s return 0; }\n' "$HDR" "$2" > "$TMP/n.lyx"
  local out rc; out="$("$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -o "$TMP/n" 2>&1)"; rc=$?
  if [ $rc -ne 0 ] && grep -qF -- "$3" <<<"$out"; then ok "$1"; else no "$1" "rc=$rc"; fi
}
weist "unbekanntes Feld"  'var p: P := P { z: 1 };'          "unknown field"
weist "doppeltes Feld"    'var p: P := P { t: 1, t: 2 };'    "Feld doppelt angegeben"
weist "unbekannter Typ"   'var p: P := Q { t: 1 };'          "kein Struktur-Typ"
weist "Klasse"            'var c: C := C { t: 1 };'          "nur fuer \`struct\`-Typen"
weist "Ziel ist int64"    'var x: int64 := P { t: 1 };'     "int64 erwartet"
# Werttyp je Feld (bis hierher uebersetzte das ohne Meldung; `s.f := i` legte die
# Ganzzahlbits in das f64-Feld und las 0.0).
weist "pchar ins int64-Feld (Literal)"  'var p: P := P { t: "x"c };'            "int64 erwartet, pchar"
weist "pchar ins int64-Feld"            'var p: P; p.t := "x"c;'               "int64 erwartet, pchar"
weist "int64 ins pchar-Feld"            'var p: P; p.s := 5;'                  "pchar erwartet, int64"
weist "Klassenfeld"                     'var c: C := new C(); c.t := "x"c;'    "int64 erwartet, pchar"
weist "Cast-Feld ueber Array"           'var a: P[2]; a[1].t := "x"c;'         "int64 erwartet, pchar"
weist "int-Variable ins f64-Feld"       'var p: F; var i: int64 := 3; p.f := i;' "f64 erwartet, int64"
weist "Bereichstyp-Feld (Literal)"      'var p: R := R { r: 200 };'            "ausserhalb des Bereichs"
weist "Bereichstyp-Feld"                'var p: R; p.r := 200;'                "ausserhalb des Bereichs"
weist "con"               'con K: P := P { t: 1 };'          "kein konstanter Ausdruck"

# Gegenprobe: 0 als Nullzeiger, `as`, Ganzzahlliteral ins f64-Feld bleiben erlaubt.
cat > "$TMP/erl.lyx" <<'LYX'
import std.io;
type P = struct { t: int64; s: pchar; f: f64; };
fn main(): int64 {
  var p: P := P { t: "ab"c as int64, s: 0, f: 2 };
  var q: P; q.s := "ok"c; q.t := p.t - p.t + 4; q.f := 1;
  PrintInt(q.t); PrintStr(q.s); PrintInt((p.f + q.f) as int64); PrintStrLn(""c);
  return 0;
}
LYX
EXP_erl='4ok3'
lauf erl "" ""

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
