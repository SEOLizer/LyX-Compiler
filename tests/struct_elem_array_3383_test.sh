#!/usr/bin/env bash
# tests/struct_elem_array_3383_test.sh -- Struct-Arrays, Rest von #3272/#3355 (#3383).
#
# 1. `push` eines Structs auf `Array<S>` / `S[]`: schrieb einen 8-Byte-Slot mit
#    der ADRESSE der Quelle und wuchs mit Schrittweite 8; `a[1].x` las daneben.
#    Jetzt liegen die Elemente inline (Schrittweite = Groesse, mindestens 8) und
#    push kopiert den Inhalt -- x86, arm64, riscv64.
# 2. Structs bis 8 Byte als Element dynamischer Arrays fielen in den Zeigerpfad
#    (Schwelle `> 8`): `a[i] := s` und push teilten das Objekt mit `s`. Auch auf
#    x86 bei der festen Form `S[N]`.
# 3. `[N][M]S` global und lokal: x86 meldete #2134 bzw. belegte keine Objekte.
#    Die IR-Ziele kennen mehrdimensionale Arrays gar nicht (auch nicht fuer
#    Ganzzahlen; SIGSEGV) und weisen sie jetzt LAUT ab.
# 5. `var q: Q;` ohne `new` mit einem `[N]S`-Feld: die Objekt-Slots legte nur der
#    `new`-Pfad an, der Zugriff schrieb durch eine Null (SIGSEGV, x86).
# 6. `[4]f32` als Strukturfeld: x86 las 0 (rohe 32 Bit als Ganzzahl); die IR-Ziele
#    behandelten `v.f[1] as f64` als Ganzzahl (rohe f64-Bits).
# (4. globales `[N]Klasse`: gemessen, kein Fehler dieses Issues -- siehe Bericht.)
#
# Geprueft wird die WIRKUNG, beide Seiten: die Kopie darf die Quelle NICHT teilen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

ZIELE="x86"
[ -n "$QEMU_ARM64" ] && ZIELE="$ZIELE arm64" || echo "HINWEIS: Emulator fuer arm64 fehlt"
[ -n "$QEMU_RISCV64" ] && ZIELE="$ZIELE riscv" || echo "HINWEIS: Emulator fuer riscv fehlt"

fall() { # name erwartet  (Quelle auf stdin)
  local name="$1" erw="$2" z
  cat > "$TMP/$name.lyx"
  for z in $ZIELE; do
    local opt="" q=""
    [ "$z" = arm64 ] && { opt="--target=arm64"; q="$QEMU_ARM64"; }
    [ "$z" = riscv ] && { opt="--target=riscv"; q="$QEMU_RISCV64"; }
    if ! (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" $opt "$TMP/$name.lyx" -o "$TMP/$name.$z" >"$TMP/$name.$z.log" 2>&1); then
      no "$name $z" "uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/$name.$z.log")"; continue
    fi
    local got
    got=$( cd "$TMP" && timeout 60 $q "$TMP/$name.$z" 2>&1 | tr '\n' ' ' ); got="${got% }"
    if [ "$got" = "$erw" ]; then ok "$name $z: $got"; else no "$name $z" "'$got' erwartet '$erw'"; fi
  done
}

fall push_grosse_structs '5 8 10 7' <<'LYX'
type S = struct { x: int64; y: int64; z: int64; };
fn main(): int64 {
  var a: Array<S>;
  var s: S;
  s.x := 5; s.y := 6; s.z := 7;
  a.push(s);
  s.x := 8; s.y := 9; s.z := 10;
  a.push(s);
  PrintLn(StrFromInt(a[0].x));
  PrintLn(StrFromInt(a[1].x));
  PrintLn(StrFromInt(a[1].z));
  PrintLn(StrFromInt(a[0].z));
  return 0;
}
LYX
fall push_wachstum_und_12_byte '0 30 400 4 13516500 3000' <<'LYX'
type T3 = struct { a: int32; b: int32; c: int32; };
type W = struct { x: int64; y: int64; z: int64; };
fn main(): int64 {
  var a: Array<T3>;
  var i: int64 := 0;
  var t: T3;
  while (i < 5) { t.a := i; t.b := i * 10; t.c := i * 100; a.push(t); i := i + 1; }
  PrintLn(StrFromInt(a[0].a)); PrintLn(StrFromInt(a[3].b)); PrintLn(StrFromInt(a[4].c)); PrintLn(StrFromInt(a[4].a));
  var b: Array<W>;
  var w: W;
  i := 0;
  while (i < 3000) { w.x := i; w.y := i * 2; w.z := 7; b.push(w); i := i + 1; }
  var s: int64 := 0;
  i := 0;
  while (i < 3000) { s := s + b[i].x + b[i].y + b[i].z; i := i + 1; }
  PrintLn(StrFromInt(s)); PrintLn(StrFromInt(len(b)));
  return 0;
}
LYX
fall push_klammernform_und_leeres_literal '21 3 5 4000 4000' <<'LYX'
type W = struct { x: int64; y: int64; z: int64; };
fn main(): int64 {
  var a: W[];
  var b: W[] := [];
  var w: W;
  var i: int64 := 0;
  while (i < 4000) { w.x := i; w.y := 1; w.z := 2; a.push(w); b.push(w); i := i + 1; }
  PrintLn(StrFromInt(a[3].x + a[3].y + a[3].z + 15));
  PrintLn(StrFromInt(a[1].x + a[1].y + a[1].z - 1));
  PrintLn(StrFromInt(b[2].x + b[2].y + b[2].z));
  PrintLn(StrFromInt(len(a)));
  PrintLn(StrFromInt(len(b)));
  return 0;
}
LYX
fall kleine_structs_kopieren '5 9 77 78' <<'LYX'
type T = struct { v: int64; };
fn main(): int64 {
  var a: Array<T>;
  var s: T;
  s.v := 5;
  a.push(s);
  s.v := 9;
  a.push(s);
  PrintLn(StrFromInt(a[0].v));
  PrintLn(StrFromInt(a[1].v));
  var t: T;
  t.v := 77;
  a[0] := t;
  t.v := 78;
  PrintLn(StrFromInt(a[0].v));
  var f: [2]T;
  f[1] := t;
  t.v := 1;
  PrintLn(StrFromInt(f[1].v));
  return 0;
}
LYX
fall kleine_structs_new_n '3 4 3 4' <<'LYX'
type P = struct { a: int32; b: int32; };
fn main(): int64 {
  var a: P[] := new P[3];
  var p: P;
  p.a := 3; p.b := 4;
  a[1] := p;
  p.a := 99;
  PrintLn(StrFromInt(a[1].a));
  PrintLn(StrFromInt(a[1].b));
  var q: P := a[1];
  PrintLn(StrFromInt(q.a));
  PrintLn(StrFromInt(q.b));
  return 0;
}
LYX
fall var_q_ohne_new '1 4 7 1 4' <<'LYX'
type P = struct { a: int64; b: int64; };
type Q = struct { arr: [3]P; n: int64; };
fn fuelle(ref q: Q): void { q.arr[1].a := 7; }
fn main(): int64 {
  var q: Q;
  q.arr[0].a := 1; q.arr[2].b := 4;
  PrintLn(StrFromInt(q.arr[0].a));
  PrintLn(StrFromInt(q.arr[2].b));
  fuelle(q);
  PrintLn(StrFromInt(q.arr[1].a));
  var r: Q := new Q();
  r.arr[0].a := 1; r.arr[2].b := 4;
  PrintLn(StrFromInt(r.arr[0].a));
  PrintLn(StrFromInt(r.arr[2].b));
  return 0;
}
LYX
fall f32_strukturfeld '2.50 4.00 1.50 2.50 9 10' <<'LYX'
import std.io;
type V = struct { a: int64; f: [4]f32; b: int64; };
fn main(): int64 {
  var v: V;
  v.a := 9; v.b := 10;
  v.f[0] := 1.5; v.f[1] := 2.5; v.f[3] := 4.0;
  var x: f32 := v.f[1];
  PrintLn(FloatToStr(x as f64, 2));
  var y: f32 := v.f[3];
  PrintLn(FloatToStr(y as f64, 2));
  var z: f32 := v.f[0];
  PrintLn(FloatToStr(z as f64, 2));
  PrintLn(FloatToStr(v.f[1] as f64, 2));
  PrintLn(StrFromInt(v.a)); PrintLn(StrFromInt(v.b));
  return 0;
}
LYX

# --- [N][M]S: nur x86; die IR-Ziele weisen LAUT ab ---------------------------
x86only() { # name erwartet (Quelle auf stdin)
  local name="$1" erw="$2"
  cat > "$TMP/$name.lyx"
  if ! (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/$name.lyx" -o "$TMP/$name.x86" >"$TMP/$name.log" 2>&1); then
    no "$name x86" "uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/$name.log")"; return
  fi
  local got
  got=$( cd "$TMP" && timeout 60 "$TMP/$name.x86" 2>&1 | tr '\n' ' ' ); got="${got% }"
  if [ "$got" = "$erw" ]; then ok "$name x86: $got"; else no "$name x86" "'$got' erwartet '$erw'"; fi
}
x86only global_2d_struct '5 6 1 5' <<'LYX'
type S = struct { x: int64; y: int64; };
var g: [2][3]S;
fn main(): int64 {
  g[1][2].x := 5; g[1][2].y := 6; g[0][0].x := 1;
  PrintLn(StrFromInt(g[1][2].x));
  PrintLn(StrFromInt(g[1][2].y));
  PrintLn(StrFromInt(g[0][0].x));
  var s: S;
  s.x := 5;
  g[0][1] := s;
  s.x := 100;
  PrintLn(StrFromInt(g[0][1].x));
  return 0;
}
LYX
x86only lokal_2d_struct '5 6 1 5 0' <<'LYX'
type S = struct { x: int64; y: int64; };
fn main(): int64 {
  var g: [2][3]S;
  g[1][2].x := 5; g[1][2].y := 6; g[0][0].x := 1;
  PrintLn(StrFromInt(g[1][2].x));
  PrintLn(StrFromInt(g[1][2].y));
  PrintLn(StrFromInt(g[0][0].x));
  var s: S;
  s.x := 5;
  g[0][1] := s;
  s.x := 100;
  PrintLn(StrFromInt(g[0][1].x));
  PrintLn(StrFromInt(g[1][0].x));
  return 0;
}
LYX
for z in arm64 riscv; do
  [ "$z" = arm64 ] && [ -z "$QEMU_ARM64" ] && continue
  [ "$z" = riscv ] && [ -z "$QEMU_RISCV64" ] && continue
  cat > "$TMP/zd.lyx" <<'LYX'
fn main(): int64 {
  var g: [2][3]int64;
  g[1][2] := 5;
  PrintLn(StrFromInt(g[1][2]));
  return 0;
}
LYX
  (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" --target=$z "$TMP/zd.lyx" -o "$TMP/zd.$z" >"$TMP/zd.$z.log" 2>&1); rc=$?
  if [ $rc -ne 0 ] && grep -q "#3383" "$TMP/zd.$z.log" && [ ! -s "$TMP/zd.$z" ]; then ok "2D-Array $z: laut abgewiesen"; else no "2D-Array $z" "rc=$rc: $(grep -m1 -iE 'error|lyxc' "$TMP/zd.$z.log")"; fi
done

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
