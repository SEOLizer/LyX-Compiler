#!/usr/bin/env bash
# tests/vektor_startwert_3845_test.sh -- #3845: der ganzzahlige Autovektorisierer
# (cg_vmEmit / cg_vrEmit) muss beim STARTWERT des Zaehlers beginnen, nicht bei 0.
# Vergleich gegen --debug (dort ist keine Vektorfassung aktiv;
# -O0 vektorisiert ebenfalls und taugt nicht als Vergleich): Sammler, Endwert von i und der GANZE Zielpuffer
# (also auch das, was nicht beschrieben werden darf). Indexabhaengige Werte,
# damit ein gleich langes, aber verschobenes Fenster auffaellt.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/s.lyx" <<'LYX'
unit main;
import std.io;
import std.alloc;

fn plus1_n(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < n) { poke8(c + i, peek8(a + i) + peek8(b + i)); i := i + 1; }
  return i;
}
fn plus1_100(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < 100) { poke8(c + i, peek8(a + i) + peek8(b + i)); i := i + 1; }
  return i;
}
fn kopie1_n(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < n) { poke8(c + i, peek8(a + i)); i := i + 1; }
  return i;
}
fn kopie1_100(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < 100) { poke8(c + i, peek8(a + i)); i := i + 1; }
  return i;
}
fn mal1_n(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < n) { poke8(c + i, peek8(a + i) * peek8(b + i)); i := i + 1; }
  return i;
}
fn mal1_100(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < 100) { poke8(c + i, peek8(a + i) * peek8(b + i)); i := i + 1; }
  return i;
}
fn sum1s(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st; var s: int64 := 5;
  while (i < n) { s := s + peek8(a + i); i := i + 1; }
  return s * 1000 + i;
}
fn plus2_n(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < n) { poke16(c + i*2, peek16(a + i*2) + peek16(b + i*2)); i := i + 1; }
  return i;
}
fn plus2_100(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < 100) { poke16(c + i*2, peek16(a + i*2) + peek16(b + i*2)); i := i + 1; }
  return i;
}
fn kopie2_n(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < n) { poke16(c + i*2, peek16(a + i*2)); i := i + 1; }
  return i;
}
fn kopie2_100(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < 100) { poke16(c + i*2, peek16(a + i*2)); i := i + 1; }
  return i;
}
fn mal2_n(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < n) { poke16(c + i*2, peek16(a + i*2) * peek16(b + i*2)); i := i + 1; }
  return i;
}
fn mal2_100(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < 100) { poke16(c + i*2, peek16(a + i*2) * peek16(b + i*2)); i := i + 1; }
  return i;
}
fn sum2s(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st; var s: int64 := 5;
  while (i < n) { s := s + peek16(a + i*2); i := i + 1; }
  return s * 1000 + i;
}
fn plus4_n(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < n) { poke32(c + i*4, peek32(a + i*4) + peek32(b + i*4)); i := i + 1; }
  return i;
}
fn plus4_100(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < 100) { poke32(c + i*4, peek32(a + i*4) + peek32(b + i*4)); i := i + 1; }
  return i;
}
fn kopie4_n(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < n) { poke32(c + i*4, peek32(a + i*4)); i := i + 1; }
  return i;
}
fn kopie4_100(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < 100) { poke32(c + i*4, peek32(a + i*4)); i := i + 1; }
  return i;
}
fn sum4s(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st; var s: int64 := 5;
  while (i < n) { s := s + peek32(a + i*4); i := i + 1; }
  return s * 1000 + i;
}
fn sum4u(a: int64, b: int64, c: int64, n: int64, st: int64): int64 {
  var i: int64 := st; var s: int64 := 5;
  while (i < n) { s := s + (peek32(a + i*4) & 0xFFFFFFFF); i := i + 1; }
  return s * 1000 + i;
}

fn rueck(a: int64, c: int64, st: int64): int64 {
  var i: int64 := st;
  while (i < 100) { poke32(c + i*4, peek32(a + i*4) + peek32(a + i*4)); i := i + 1; }
  return i;
}
fn neu(c: int64) { var k: int64 := 0; while (k < 2048) { var t: int64 := (k * 13 + 7) & 0xFF; poke8(c + k, t); k += 1; } }
fn summe(c: int64): int64 { var h: int64 := 0; var k: int64 := 0; while (k < 2048) { var t: int64 := peek8(c + k); h := h * 31 + t; k += 1; } return h; }
fn main(): int64 {
  var ra: int64 := alloc(2048); var rb: int64 := alloc(2048); var rc: int64 := alloc(2048);
  var k: int64 := 0;
  while (k < 2048) { var x: int64 := (k * 37 + 11) & 0xFF; var y: int64 := (k * 101 + 3) & 0xFF; poke8(ra + k, x); poke8(rb + k, y); k += 1; }
  var st: int64 := alloc(96);
  poke64(st, 0); poke64(st+8, 1); poke64(st+16, 30); poke64(st+24, 63); poke64(st+32, 83); poke64(st+40, 95);
  poke64(st+48, 99); poke64(st+56, 100); poke64(st+64, 101); poke64(st+72, 130); poke64(st+80, 0 - 3); poke64(st+88, 17);
  var a: int64 := ra + 256; var b: int64 := rb + 256; var c: int64 := rc + 256;
  var j: int64 := 0;
  while (j < 12) {
    var s: int64 := peek64(st + j*8);
    neu(rc); var r_plus1_n: int64 := plus1_n(a, b, c, 100, s);
    Print("plus1_n start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_plus1_n)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_plus1_100: int64 := plus1_100(a, b, c, 100, s);
    Print("plus1_100 start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_plus1_100)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_kopie1_n: int64 := kopie1_n(a, b, c, 100, s);
    Print("kopie1_n start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_kopie1_n)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_kopie1_100: int64 := kopie1_100(a, b, c, 100, s);
    Print("kopie1_100 start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_kopie1_100)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_mal1_n: int64 := mal1_n(a, b, c, 100, s);
    Print("mal1_n start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_mal1_n)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_mal1_100: int64 := mal1_100(a, b, c, 100, s);
    Print("mal1_100 start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_mal1_100)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_sum1s: int64 := sum1s(a, b, c, 100, s);
    Print("sum1s start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_sum1s)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_plus2_n: int64 := plus2_n(a, b, c, 100, s);
    Print("plus2_n start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_plus2_n)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_plus2_100: int64 := plus2_100(a, b, c, 100, s);
    Print("plus2_100 start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_plus2_100)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_kopie2_n: int64 := kopie2_n(a, b, c, 100, s);
    Print("kopie2_n start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_kopie2_n)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_kopie2_100: int64 := kopie2_100(a, b, c, 100, s);
    Print("kopie2_100 start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_kopie2_100)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_mal2_n: int64 := mal2_n(a, b, c, 100, s);
    Print("mal2_n start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_mal2_n)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_mal2_100: int64 := mal2_100(a, b, c, 100, s);
    Print("mal2_100 start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_mal2_100)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_sum2s: int64 := sum2s(a, b, c, 100, s);
    Print("sum2s start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_sum2s)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_plus4_n: int64 := plus4_n(a, b, c, 100, s);
    Print("plus4_n start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_plus4_n)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_plus4_100: int64 := plus4_100(a, b, c, 100, s);
    Print("plus4_100 start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_plus4_100)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_kopie4_n: int64 := kopie4_n(a, b, c, 100, s);
    Print("kopie4_n start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_kopie4_n)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_kopie4_100: int64 := kopie4_100(a, b, c, 100, s);
    Print("kopie4_100 start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_kopie4_100)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_sum4s: int64 := sum4s(a, b, c, 100, s);
    Print("sum4s start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_sum4s)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_sum4u: int64 := sum4u(a, b, c, 100, s);
    Print("sum4u start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_sum4u)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    neu(rc); var r_rueck: int64 := rueck(c, c + 4, s);
    Print("rueck start="); Print(IntToStr(s)); Print(" r="); Print(IntToStr(r_rueck)); Print(" c="); PrintLn(IntToStr(summe(rc)));
    j += 1;
  }
  return 0;
}
LYX

lauf() { # name, Schalter...
  local n=$1; shift
  (cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$@" s.lyx -o "$n" >"$n.log" 2>&1) || return 1
  timeout 60 "$TMP/$n" >"$TMP/$n.out" 2>&1
}

if ! lauf o0 --debug; then no "skalar" "Vergleichsweg laeuft nicht: $(grep -m1 -iE 'error' "$TMP/o0.log")"; echo "=== PASS=$PASS FAIL=$FAIL"; exit 1; fi

ziel() { [ "$1" = standard ] || echo "--target-cpu=$1"; }
CPUS="standard"
grep -qw avx2 /proc/cpuinfo && CPUS="$CPUS avx2"
grep -qw avx512f /proc/cpuinfo && CPUS="$CPUS avx512"
for c in $CPUS; do
  if ! lauf "$c" --opt=O2 $(ziel $c) --compile-profile="$TMP/p.json" --compile-profile-level=detailed; then
    no "$c" "uebersetzt/laeuft nicht"; continue
  fi
  if cmp -s "$TMP/o0.out" "$TMP/$c.out"; then ok "$c: $(wc -l < "$TMP/$c.out") Faelle wie skalar"
  else no "$c" "$(diff "$TMP/o0.out" "$TMP/$c.out" | head -6)"; fi
  # Ohne diesen Nachweis waere der Test auch gruen, wenn nichts vektorisiert wird.
  # Genau: 17 elementweise (samt ueberlappendem "rueck") und 4 Reduktionen.
  N="$(python3 -I - "$TMP/p.json" <<'PY'
import json,sys,collections
z=collections.Counter()
for x in json.load(open(sys.argv[1])).get('decisions',[]):
    if x.get('pass_id')=='vectorize' and x.get('outcome')=='applied' and ((x.get('location') or {}).get('file') or '').endswith('s.lyx'):
        z[x.get('reason_code')]+=1
print(z['VECTOR_APPLIED_ALIAS_CHECKED_AT_RUNTIME'], z['VR_APPLIED_SUM'])
PY
)"
  if [ "$N" = "17 4" ]; then ok "$c: angewendet (abbildend Reduktion) = $N"
  else no "$c" "angewendet = '$N', erwartet '17 4'"; fi
done

# Referenz ausserhalb des x86-Backends (arm64 vektorisiert nicht).
if command -v ${QEMU_ARM64:-qemu-fehlt} >/dev/null 2>&1; then
  if (cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" --target=arm64 s.lyx -o arm >arm.log 2>&1) \
     && timeout 120 ${QEMU_ARM64:-qemu-fehlt} "$TMP/arm" >"$TMP/arm.out" 2>&1 && cmp -s "$TMP/o0.out" "$TMP/arm.out"; then
    ok "arm64 (qemu) wie x86 skalar"
  else no "arm64" "$(diff "$TMP/o0.out" "$TMP/arm.out" 2>&1 | head -6)"; fi
else echo "SKIP arm64: ${QEMU_ARM64:-qemu-fehlt} fehlt"; fi

echo "=== PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
