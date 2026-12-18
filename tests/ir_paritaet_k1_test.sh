#!/usr/bin/env bash
# tests/ir_paritaet_k1_test.sh — Tanz K1: der IR-Weg (arm64, riscv64) rechnet
# wie x86-64. Jeder Fall laeuft auf DREI Zielen und wird gegen einen FESTEN
# Wert gehalten, nicht gegeneinander: stuenden alle drei gleich daneben,
# waere ein Vergleich untereinander gruen.
#
#   #3148 uint64-Division/Modulo     #3176 len(new T[n])      #3177 limit(N)
#   #3229 Print von bool             #3232 Print(peek64/fAbs) #3231 range/wraps
#   #3108 len(parallel Array)        #2949 Typposition ohne Anfangswert
#   #2882 parallel Array auf riscv   #2829 DirList/getdents64
#   #3109/#3230 Warnung bei ignorierten Pruefschaltern
#   #3236 @overflow_check (arm64/riscv): Wert statt Warnung
#
# Beide Seiten: wo eine Zusicherung gilt, steht daneben der Fall, der sie NICHT
# ausloest (gueltiger Wert, Grenzfall, anderes Ziel ohne Warnung).
#
# Ohne qemu wird nur uebersetzt — und das ist laut, nicht gruen: der Lauf endet
# dann mit FAIL, damit ein Rechner ohne Emulator nichts Ungemessenes meldet.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then
  no "qemu" "beide Emulatoren (arm64, riscv64) werden gebraucht (arm64='$QEMU_ARM64' riscv='$QEMU_RISCV64')"
fi

# lauf ZIEL BIN -> Ausgabe (Zeilen durch Leerzeichen), rc in $RC
lauf() {
  case "$1" in
    x86)   (ulimit -c 0; cd "$TMP"; timeout 20 "$2" 2>"$TMP/err.txt") ;;
    arm64) (ulimit -c 0; cd "$TMP"; timeout 60 "$QEMU_ARM64" "$2" 2>"$TMP/err.txt") ;;
    riscv) (ulimit -c 0; cd "$TMP"; timeout 60 "$QEMU_RISCV64" "$2" 2>"$TMP/err.txt") ;;
  esac
}
ziel_flag() { case "$1" in x86) echo "";; arm64) echo "--target=arm64";; riscv) echo "--target=riscv";; lyxos) echo "--target=lyxos";; i386) echo "--target=i386";; esac; }

# pruefe NAME ERWARTET QUELLE [ZIELE] — Ausgabe muss auf jedem Ziel ERWARTET sein.
pruefe() {
  local name="$1" erwartet="$2" quelle="$3" ziele="${4:-x86 arm64 riscv}"
  printf "%s" "$quelle" > "$TMP/c.lyx"
  local z
  for z in $ziele; do
    rm -f "$TMP/c.$z"
    if ! (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" $(ziel_flag $z) "$TMP/c.lyx" -o "$TMP/c.$z") >"$TMP/c.log" 2>&1; then
      no "$name [$z]" "uebersetzt nicht: $(grep -i 'error\|kann\|Opcode' "$TMP/c.log" | head -1)"; continue
    fi
    local got; got="$(lauf $z "$TMP/c.$z" | tr '\n' ' ')"; got="${got% }"
    if [ "$got" = "$erwartet" ]; then ok "$name [$z]"; else no "$name [$z]" "'$got' statt '$erwartet'"; fi
  done
}

# bricht NAME MELDUNG QUELLE — rc != 0 und die Meldung auf stderr/stdout.
bricht() {
  local name="$1" meldung="$2" quelle="$3" ziele="${4:-x86 arm64 riscv}"
  printf "%s" "$quelle" > "$TMP/c.lyx"
  local z
  for z in $ziele; do
    rm -f "$TMP/c.$z"
    if ! (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" $(ziel_flag $z) "$TMP/c.lyx" -o "$TMP/c.$z") >"$TMP/c.log" 2>&1; then
      no "$name [$z]" "uebersetzt nicht: $(grep -i 'error\|kann\|Opcode' "$TMP/c.log" | head -1)"; continue
    fi
    local out; out="$(lauf $z "$TMP/c.$z" 2>&1; echo "RC=$?")"
    local rc="${out##*RC=}"
    if [ "$rc" != "0" ] && { echo "$out" | grep -q "$meldung" || grep -q "$meldung" "$TMP/err.txt"; }; then
      ok "$name [$z]"
    else no "$name [$z]" "rc=$rc, Meldung '$meldung' fehlt: $(echo "$out" | head -2 | tr '\n' ' ')"; fi
  done
}

# --- #3148 uint64-Division und -Modulo ---------------------------------------
# Werte, die mit VORZEICHEN falsch waeren: Bit 63 gesetzt links, Bit 63 gesetzt
# rechts, beides, und der gewoehnliche Fall (nichtnegativ) als Gegenprobe.
pruefe "uint64_div_mod" "6148914691236517205 5 3074457345618258602 2 1 9223372036854775807 0 5 14 2 3 1" '
import std.io;
fn d(x: uint64, y: uint64): int64 { var q: uint64 := x / y; return q as int64; }
fn m(x: uint64, y: uint64): int64 { var r: uint64 := x % y; return r as int64; }
fn main(): int64 {
  var max: uint64 := 18446744073709551615;
  var h: uint64 := 9223372036854775808;
  Print(d(max, 3)); PrintLn(""c);                 // links gross
  Print(m(max, 10)); PrintLn(""c);
  Print(d(h, 3)); PrintLn(""c);                    // 2^63 / 3
  Print(m(h, 3)); PrintLn(""c);
  Print(d(max, h)); PrintLn(""c);                  // rechts gross: Quotient 1
  Print(m(max, h)); PrintLn(""c);                  //   Rest 2^63-1
  Print(d(5, h)); PrintLn(""c);                    // links klein, rechts gross: 0
  Print(m(5, h)); PrintLn(""c);                    //   Rest 5
  Print(d(100, 7)); PrintLn(""c);                  // beide klein: wie vorher
  Print(m(100, 7)); PrintLn(""c);
  Print(d(7, 2)); PrintLn(""c);
  Print(m(7, 2)); PrintLn(""c);
  return 0;
}'
# Gegenprobe: vorzeichenbehaftete Division bleibt vorzeichenbehaftet.
pruefe "int64_div_bleibt_vorzeichenbehaftet" "-3 -1 -3 1" '
import std.io;
fn main(): int64 {
  var a: int64 := 0 - 7; var b: int64 := 2;
  var q1: int64 := a / b; var r1: int64 := a % b;
  var c: int64 := 7; var e: int64 := 0 - 2;
  var q2: int64 := c / e; var r2: int64 := c % e;
  PrintLn(q1); PrintLn(r1); PrintLn(q2); PrintLn(r2);
  return 0;
}'

# --- #3176 len(new T[n]) -------------------------------------------------------
pruefe "len_new_array" "3 7 0 9 0 3" '
import std.io;
fn main(): int64 {
  var d: array := new int64[3];
  d[0] := 7; d[2] := 9;
  var a: int64 := len(d); var b: int64 := d[0]; var c: int64 := d[1]; var f: int64 := d[2];
  var e: array := new int64[](5);
  var g: int64 := len(e);
  var s: int64 := 0; var i: int64 := 0;
  while (i < len(d)) { s := s + 1; i := i + 1; }
  Print(a); PrintLn(""c); Print(b); PrintLn(""c); Print(c); PrintLn(""c); Print(f); PrintLn(""c); Print(g); PrintLn(""c); Print(s); PrintLn(""c);
  return 0;
}'

# --- #3177 limit(N) -------------------------------------------------------------
# Beide Seiten: die Schranke wird ERREICHT (3 Durchlaeufe, kein Abbruch) und
# ueberschritten (Abbruch mit Meldung).
pruefe "limit_erreicht_ohne_abbruch" "3" '
import std.io;
con N: int64 := 3;
fn main(): int64 {
  var i: int64 := 0;
  while (i < 3) limit(N) { i := i + 1; }
  Print(i); PrintLn(""c);
  return 0;
}'
bricht "limit_ueberschritten" "Schleifenschranke ueberschritten: limit(3)" '
import std.io;
fn main(): int64 {
  var i: int64 := 0;
  while (1 == 1) limit(3) { i := i + 1; }
  Print(i); PrintLn(""c);
  return 0;
}'

# --- #3229/#3232 Print von bool und Builtin-Ergebnissen ----------------------------
pruefe "print_bool_und_builtins" "true true false true true true true false true 5 7 x=false y=true 42 2.500000" '
import std.io;
type P = struct { ok: bool; n: int64; }
var gb: bool := true;
fn ist(x: int64): bool { return x > 3; }
fn main(): int64 {
  var a: int64 := 5;
  var b: bool := false;
  var p: P;
  p.ok := true; p.n := 7;
  var arr: [2]bool;
  arr[1] := true;
  var z: int64 := alloc(16);
  poke64(z, 42);
  var f: f64 := 2.5;
  PrintLn(true);
  PrintLn(a > 3);
  PrintLn(b);
  PrintLn(!b);
  PrintLn(gb);
  PrintLn(p.ok);
  PrintLn(arr[1]);
  PrintLn(arr[0]);
  PrintLn(ist(a));
  PrintLn(a);
  PrintLn(p.n);
  Print("x=", a > 9, " y=", a == 5, "\n");
  PrintLn(peek64(z));
  PrintLn(fAbs(f));
  return 0;
}'

# --- #3231 range und wraps ------------------------------------------------------------
pruefe "range_wraps_werte" "100 0 10 359 359 0 -3 4 4 50" '
import std.io;
type Percent = int64 range 0..100;
type Kurs = int64 wraps 0..359;
type Neg = int64 wraps -5..4;
var gp: Percent := 5;
fn h(a: int64): int64 { var p: Percent := a; return p; }
fn w(a: int64): int64 { var k: Kurs := a; return k; }
fn n(a: int64): int64 { var k: Neg := a; return k; }
fn gs(a: int64): int64 { gp := a; return gp; }
fn main(): int64 {
  PrintLn(h(100)); PrintLn(h(0));
  PrintLn(w(370)); PrintLn(w(0 - 1)); PrintLn(w(359)); PrintLn(w(720));
  PrintLn(n(7)); PrintLn(n(0 - 6)); PrintLn(n(4));
  PrintLn(gs(50));
  return 0;
}'
bricht "range_ueber_der_grenze" "Bereichstyp Percent" '
import std.io;
type Percent = int64 range 0..100;
fn h(a: int64): int64 { var p: Percent := a; return p; }
fn main(): int64 { PrintLn(h(101)); return 0; }'
bricht "range_unter_der_grenze" "Bereichstyp Percent" '
import std.io;
type Percent = int64 range 0..100;
fn h(a: int64): int64 { var p: Percent := a; return p; }
fn main(): int64 { PrintLn(h(0 - 1)); return 0; }'
bricht "range_zuweisung" "Bereichstyp Percent" '
import std.io;
type Percent = int64 range 0..100;
fn g(a: int64): int64 { var p: Percent := 1; p := a; return p; }
fn main(): int64 { PrintLn(g(101)); return 0; }'

# --- #3108 len(parallel Array) und #2882 parallel Array auf allen Zielen -----------------
pruefe "parallel_len_schleife" "1024 1024 4 1024" '
import std.io;
fn main(): int64 {
  var a: parallel Array<f64> := parallel Array<f64>(1024);
  a[0] := 1.0; a[1] := 5.0;
  var n: int64 := len(a);
  var z: int64 := 0; var i: int64 := 0;
  while (i < len(a)) { z := z + 1; i := i + 1; }
  var b: parallel Array<int64> := parallel Array<int64>(4);
  var m: int64 := len(b);
  // a[1] beschrieben: die Laenge darf davon nicht abhaengen (alter Fehler: [p+8])
  a[1] := 7.0;
  var n2: int64 := len(a);
  Print(n); PrintLn(""c); Print(z); PrintLn(""c); Print(m); PrintLn(""c); Print(n2); PrintLn(""c);
  return 0;
}'
# f32/f64/int32, + - * / und Negation, Werte, die ein falscher Weg nicht trifft.
# Auf x86 gemessen und von Hand gegengerechnet:
#   c[i] = 1.5*(i+1), d[i] = 0.1*(i+2)
#   (c+d)[0]=1.7 (c+d)[4]=8.1 (c*d)[1]=0.9 (c/d)[2]=11.25 (c-d)[3]=5.5 (-c)[4]=-7.5
pruefe "parallel_f32_f64_int32" "1.700000 8.100000 0.900000 11.250000 5.500000 -7.500000 5 0.300000 6.500000 2000000005 -4 -10" '
import std.io;
fn main(): int64 {
  var c: parallel Array<f32> := parallel Array<f32>(5);
  var d: parallel Array<f32> := parallel Array<f32>(5);
  var i: int64 := 0;
  while (i < 5) { c[i] := 1.5 * (i + 1); d[i] := 0.1 * (i + 2); i := i + 1; }
  var s: parallel Array<f32> := c + d;
  var m: parallel Array<f32> := c * d;
  var q: parallel Array<f32> := c / d;
  var df: parallel Array<f32> := c - d;
  var ng: parallel Array<f32> := -c;
  var e0: f32 := s[0]; var e4: f32 := s[4];
  var m1: f32 := m[1]; var q2: f32 := q[2]; var d3: f32 := df[3]; var n4: f32 := ng[4];
  PrintLn(e0); PrintLn(e4); PrintLn(m1); PrintLn(q2); PrintLn(d3); PrintLn(n4);
  var n: int64 := len(s);
  PrintLn(n);
  var a: parallel Array<f64> := parallel Array<f64>(3);
  var b: parallel Array<f64> := parallel Array<f64>(3);
  a[0] := 0.1; a[2] := 2.5; b[0] := 0.2; b[2] := 4.0;
  var r: parallel Array<f64> := a + b;
  var r0: f64 := r[0]; var r2: f64 := r[2];
  PrintLn(r0); PrintLn(r2);
  var x: parallel Array<int32> := parallel Array<int32>(4);
  var y: parallel Array<int32> := parallel Array<int32>(4);
  x[0] := 2000000000; x[3] := -7; y[0] := 5; y[3] := 3;
  var z: parallel Array<int32> := x + y;
  var z0: int64 := z[0]; var z3: int64 := z[3];
  var w: parallel Array<int32> := x - y;
  var w3: int64 := w[3];
  PrintLn(z0); PrintLn(z3); PrintLn(w3);
  return 0;
}' "x86 riscv"
# schmale Ganzzahlbreiten wrappen auf die Breite, wie die Vektorbefehle:
# 100+100 als int8 = -56, -128+1 = -127; int16 30000+5000 = -30536.
pruefe "parallel_schmale_breiten" "-56 -127 -30536 5" '
import std.io;
fn main(): int64 {
  var x: parallel Array<int8> := parallel Array<int8>(5);
  var y: parallel Array<int8> := parallel Array<int8>(5);
  x[0] := 100; x[4] := -128; y[0] := 100; y[4] := 1;
  var z: parallel Array<int8> := x + y;
  var z0: int64 := z[0]; var z4: int64 := z[4];
  var h: parallel Array<int16> := parallel Array<int16>(3);
  var g: parallel Array<int16> := parallel Array<int16>(3);
  h[2] := 30000; g[2] := 5000;
  var s: parallel Array<int16> := h + g;
  var s2: int64 := s[2];
  var ln: int64 := len(z);
  PrintLn(z0); PrintLn(z4); PrintLn(s2); PrintLn(ln);
  return 0;
}' "x86 riscv"

# --- #2949 Typangabe mit Groesse OHNE Anfangswert -------------------------------------------
for z in x86 arm64 riscv; do
  printf '%s' 'import std.io;
fn main(): int64 { var a: parallel Array<int64>(4); a[0] := 7; PrintLn(a[0]); return 0; }' > "$TMP/c.lyx"
  (cd "$ROOT" && "$LYXC" --std-path="$ROOT" $(ziel_flag $z) "$TMP/c.lyx" -o "$TMP/c.$z") >"$TMP/c.log" 2>&1; rc=$?
  if [ $rc -ne 0 ] && grep -q "#2949" "$TMP/c.log"; then ok "parallel_ohne_anfangswert_abgewiesen [$z]"
  else no "parallel_ohne_anfangswert_abgewiesen [$z]" "rc=$rc: $(head -2 "$TMP/c.log" | tr '\n' ' ')"; fi
done
# Gegenprobe: MIT Anfangswert (so steht es in tests/) bleibt gueltig.
pruefe "parallel_mit_anfangswert_gueltig" "7" '
import std.io;
fn main(): int64 { let v: parallel Array<f32>(4) = parallel Array<f32>(4); v[0] := 7.0; PrintLn(v[0] as int64); return 0; }' "x86 arm64"

# --- #2829 DirList/getdents64 -----------------------------------------------------------------
mkdir -p "$TMP/dl/unter"; : > "$TMP/dl/eins.txt"; : > "$TMP/dl/zwei.txt"
pruefe "dirlist_eintraege" "3 8 101 5 117 8 122" "
import std.io;
import std.fs;
fn main(): int64 {
  var d: int64 := DirList(\"$TMP/dl\"c);
  var n: int64 := DirEntryCount(d);
  // Reihenfolge ist Sache des Dateisystems: die drei Namen werden SORTIERT
  // ausgegeben, damit der Wert nicht von getdents abhaengt.
  var nm: [3]pchar;
  var i: int64 := 0;
  while (i < n) { nm[i] := DirEntryName(d, i); i := i + 1; }
  var a: int64 := 0;
  while (a < n) {
    var b: int64 := a + 1;
    while (b < n) {
      if (StrCmp(nm[b], nm[a]) < 0) { var t: pchar := nm[a]; nm[a] := nm[b]; nm[b] := t; }
      b := b + 1;
    }
    a := a + 1;
  }
  Print(n); PrintLn(\"\"c);
  i := 0;
  while (i < n) {
    var l: int64 := StrLen(nm[i]);
    var c0: int64 := peek8(nm[i] as int64);
    PrintLn(l); PrintLn(c0);
    i := i + 1;
  }
  return 0;
}"

# --- #3236 @overflow_check auf dem IR-Weg: Wert statt Warnung ---------------------
# Ueberlauf mit Schalter bricht ab, auf allen drei Zielen gleich: Meldung wie
# x86 (cg_emitOverflowPanic), rc != 0. Die Gegenproben liegen an den Grenzen
# (MIN/MAX, -1, 0), wo ein falscher Test faelschlich ausloesen wuerde.
OVM="lyxc: integer overflow detected"
bricht "ovf_add_max_plus_1" "$OVM" '@overflow_check(true);
import std.io;
fn main(): int64 { var a: int64 := 9223372036854775807; var b: int64 := 1; PrintLn(a + b); return 0; }'
bricht "ovf_sub_min_minus_1" "$OVM" '@overflow_check(true);
import std.io;
fn main(): int64 { var a: int64 := (0 - 9223372036854775807) - 1; var b: int64 := 1; PrintLn(a - b); return 0; }'
bricht "ovf_mul_min_times_minus_1" "$OVM" '@overflow_check(true);
import std.io;
fn main(): int64 { var a: int64 := (0 - 9223372036854775807) - 1; var b: int64 := 0 - 1; PrintLn(a * b); return 0; }'
bricht "ovf_mul_minus_1_times_min" "$OVM" '@overflow_check(true);
import std.io;
fn main(): int64 { var a: int64 := 0 - 1; var b: int64 := (0 - 9223372036854775807) - 1; PrintLn(a * b); return 0; }'
bricht "ovf_mul_max_times_2" "$OVM" '@overflow_check(true);
import std.io;
fn main(): int64 { var a: int64 := 9223372036854775807; var b: int64 := 2; PrintLn(a * b); return 0; }'
bricht "ovf_mul_min_times_2" "$OVM" '@overflow_check(true);
import std.io;
fn main(): int64 { var a: int64 := (0 - 9223372036854775807) - 1; var b: int64 := 2; PrintLn(a * b); return 0; }'
bricht "ovf_sub_0_minus_min" "$OVM" '@overflow_check(true);
import std.io;
fn main(): int64 { var a: int64 := 0; var b: int64 := (0 - 9223372036854775807) - 1; PrintLn(a - b); return 0; }'
bricht "ovf_u64_add_carry" "$OVM" '@overflow_check(true);
import std.io;
fn main(): int64 { var u: uint64 := 18446744073709551615; var v: uint64 := 1; PrintLn((u + v) as int64); return 0; }'
bricht "ovf_u64_sub_borrow" "$OVM" '@overflow_check(true);
import std.io;
fn main(): int64 { var u: uint64 := 1; var v: uint64 := 2; PrintLn((u - v) as int64); return 0; }'
bricht "ovf_u64_mul_carry" "$OVM" '@overflow_check(true);
import std.io;
fn main(): int64 { var u: uint64 := 4294967296; var v: uint64 := 4294967296; PrintLn((u * v) as int64); return 0; }'
# Gegenprobe: Grenzwerte ohne Ueberlauf laufen durch, mit Schalter.
pruefe "ovf_grenzen_ohne_ueberlauf" "9223372036854775807 -9223372036854775807 -1 -9223372036854775808 -9223372036854775808 -9223372036854775808 0 -5 -1 -1 0 -9223372036854775807 9223372036854775806" '@overflow_check(true);
import std.io;
fn main(): int64 {
  var mx: int64 := 9223372036854775807;
  var mn: int64 := (0 - 9223372036854775807) - 1;
  var one: int64 := 1; var zero: int64 := 0; var m1: int64 := 0 - 1; var five: int64 := 5;
  PrintLn(mx + zero);
  PrintLn(mn + one);
  PrintLn(mn + mx);
  PrintLn(mn - zero);
  PrintLn(one * mn);
  PrintLn(mn * one);
  PrintLn(zero * mn);
  PrintLn(m1 * five);
  PrintLn((mx - one) - mx);
  var u: uint64 := 18446744073709551615; var uz: uint64 := 0;
  PrintLn((u + uz) as int64);
  PrintLn((u - u) as int64);
  PrintLn(m1 * mx);
  PrintLn(mx + m1);
  return 0;
}'
# uint64 aus Feld und Aufruf: Carry-Form wie x86 (#2889). Ohne Carry kein Abbruch
# (vorzeichenbehaftet waere 2^63-1 + 1 ein Ueberlauf), mit Carry der Abbruch.
pruefe "ovf_u64_feld_ohne_carry" "-9223372036854775808" '@overflow_check(true);
import std.io;
type T = struct { v: uint64; };
fn main(): int64 { var t: T; t.v := 9223372036854775807; PrintLn((t.v + 1) as int64); return 0; }'
pruefe "ovf_u64_aufruf_ohne_carry" "-9223372036854775808" '@overflow_check(true);
import std.io;
fn big(): uint64 { return 9223372036854775807; }
fn main(): int64 { PrintLn((big() + 1) as int64); return 0; }'
bricht "ovf_u64_feld_carry" "$OVM" '@overflow_check(true);
import std.io;
type T = struct { v: uint64; };
fn main(): int64 { var t: T; t.v := 18446744073709551615; PrintLn((t.v + 1) as int64); return 0; }'
bricht "ovf_u64_aufruf_carry" "$OVM" '@overflow_check(true);
import std.io;
fn big(): uint64 { return 18446744073709551615; }
fn main(): int64 { PrintLn((big() + 1) as int64); return 0; }'
# Gegenprobe ohne Schalter: derselbe Ueberlauf wraps still, auf allen Zielen.
pruefe "ovf_ohne_schalter_wraps" "-9223372036854775808" '
import std.io;
fn main(): int64 { var a: int64 := 9223372036854775807; var b: int64 := 1; PrintLn(a + b); return 0; }'

# --- #3109/#3230 ignorierte Pruefschalter sind LAUT -----------------------------------------------
warn() { # name ziel flag quelle erwartet(0|1) muster
  local name="$1" z="$2" flag="$3" quelle="$4" soll="$5" muster="$6"
  printf '%s' "$quelle" > "$TMP/c.lyx"
  (cd "$ROOT" && "$LYXC" --std-path="$ROOT" $(ziel_flag $z) $flag "$TMP/c.lyx" -o "$TMP/c.w") >"$TMP/c.log" 2>&1
  if grep -q "$muster" "$TMP/c.log"; then ist=1; else ist=0; fi
  if [ "$ist" = "$soll" ]; then ok "$name [$z]"; else no "$name [$z]" "Warnung '$muster' ist=$ist soll=$soll"; fi
}
OV='@overflow_check(true);
import std.io;
fn main(): int64 { var a: int64 := 1; PrintLn(a + 1); return 0; }'
PL='import std.io;
fn main(): int64 { var a: int64 := 1; PrintLn(a + 1); return 0; }'
# #3389: lyxos setzt die Pruefung seit #3389 um (IRO_PANIC im Kernel-Aufruf); die
# Warnung steht nur noch dort, wo es das Ziel nicht kann: i386 (arm32 ebenso).
warn "overflow_check_i386_warnt" i386 "" "$OV" 1 "@overflow_check wird fuer das Ziel"
warn "overflow_check_lyxos_still" lyxos "" "$OV" 0 "wird fuer das Ziel"
warn "overflow_check_x86_still" x86 "" "$OV" 0 "wird fuer das Ziel"
warn "overflow_check_arm64_still" arm64 "" "$OV" 0 "wird fuer das Ziel"
warn "overflow_check_riscv_still" riscv "" "$OV" 0 "wird fuer das Ziel"
# #3470: arm64/riscv/lyxos/wasm32 setzen die Pruefung um; die Warnung bleibt, wo das Ziel es nicht kann.
warn "runtime_checks_i386_warnt" i386 "--runtime-checks" "$PL" 1 "runtime-checks / @bounds_check(true) wird fuer das Ziel"
warn "runtime_checks_arm64_still" arm64 "--runtime-checks" "$PL" 0 "wird fuer das Ziel"
warn "runtime_checks_riscv_still" riscv "--runtime-checks" "$PL" 0 "wird fuer das Ziel"
warn "runtime_checks_lyxos_still" lyxos "--runtime-checks" "$PL" 0 "wird fuer das Ziel"
warn "runtime_checks_x86_still" x86 "--runtime-checks" "$PL" 0 "wird fuer das Ziel"
warn "ohne_schalter_still" arm64 "" "$PL" 0 "wird fuer das Ziel"
warn "ohne_schalter_still" riscv "" "$PL" 0 "wird fuer das Ziel"

# abweist NAME MELDUNG QUELLE — Uebersetzen MUSS auf jedem Ziel scheitern, mit MELDUNG.
abweist() {
  local name="$1" meldung="$2" quelle="$3" z
  printf "%s" "$quelle" > "$TMP/c.lyx"
  for z in x86 arm64 riscv; do
    if (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" $(ziel_flag $z) "$TMP/c.lyx" -o "$TMP/c.$z") >"$TMP/c.log" 2>&1; then
      no "$name [$z]" "uebersetzt, obwohl abzuweisen"
    elif grep -q "$meldung" "$TMP/c.log"; then ok "$name [$z]"
    else no "$name [$z]" "Meldung '$meldung' fehlt: $(head -1 "$TMP/c.log")"; fi
  done
}

# --- #2838 zweiter Wert eines Syscalls (errno) und Nutzerfunktion ohne Tupel --
# Linux-Konvention: Ergebnis in [-4095,-1] ist -errno, sonst 0. "/nonexistent"
# liefert ENOENT (2), "/" oeffnet sich (0). Der Wert wird ueber var-Zwischenstufen
# gedruckt, weil Print(fd) auf arm64/riscv keinen Typ fuer den Feldzugriff findet.
pruefe "tupel_errno_fehler" "-2 2 0" '
import src.std.lyxos.fs;
import std.io;
fn main(): int64 {
  var fd, err := sys_open("/nonexistent/lx2838"c, O_RDONLY, 0);
  var f1: int64 := fd;
  var e1: int64 := err;
  Print(f1); PrintLn(""c); Print(e1); PrintLn(""c);
  var fd2, err2 := sys_open("/"c, O_RDONLY, 0);
  var e2: int64 := err2;
  Print(e2); PrintLn(""c);
  return 0;
}'
# Nutzerfunktion ohne Tupelrueckgabe: laut auf jedem Ziel, kein Muellwert.
# Gleiche Gegenseite: sema meldet die Zerlegung (#2941), ir_lower/x86 die Nutzerfunktion.
abweist "tupel_nutzer_ohne_tupel" "Tupel" '
import std.io;
fn g(): int64 { return 1; }
fn main(): int64 { var a, b := g(); PrintLn(a); return 0; }'
# windows-arm64 hat keinen -errno-Weg: laut, nicht stiller Wert.
printf '%s' 'import src.std.lyxos.fs;
fn main(): int64 { var fd, err := sys_open("/"c, O_RDONLY, 0); return 0; }' > "$TMP/wa.lyx"
if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target=windows-arm64 "$TMP/wa.lyx" -o "$TMP/wa") >"$TMP/wa.log" 2>&1; then
  no "tupel_errno_windows_arm64" "uebersetzt, obwohl der zweite Wert dort nicht definiert ist"
elif grep -q "nicht definiert" "$TMP/wa.log"; then ok "tupel_errno_windows_arm64 [laut]"
else no "tupel_errno_windows_arm64" "ohne Meldung: $(head -1 "$TMP/wa.log")"; fi

# --- #3237 parallel Array: a.len / a.length / a.data wie len(a); a.cap abweisen ---
# Elementzahl 1024 steht bei ptr-8. Die Schleife und der Parameter pruefen den
# Weg ueber den Feldzugriff, nicht nur den Wert einer einzigen Stelle. a[1] wird
# nach der Messung beschrieben: die Laenge darf davon nicht abhaengen.
pruefe "parallel_feld_len" "1024 1024 4 1024 1024" '
import std.io;
fn f(p: parallel Array<f64>): int64 { var q: int64 := p.len; return q; }
fn main(): int64 {
  var a: parallel Array<f64> := parallel Array<f64>(1024);
  a[0] := 1.0; a[1] := 5.0;
  var n: int64 := a.len;
  var z: int64 := 0; var i: int64 := 0;
  while (i < a.len) { z := z + 1; i := i + 1; }
  var b: parallel Array<int64> := parallel Array<int64>(4);
  var m: int64 := b.length;
  a[1] := 7.0;
  var n2: int64 := a.len;
  var q: int64 := f(a);
  Print(n); PrintLn(""c); Print(z); PrintLn(""c); Print(m); PrintLn(""c); Print(n2); PrintLn(""c); Print(q); PrintLn(""c);
  return 0;
}'
# Gegenseite: ein gewoehnliches Array behaelt [p+8] fuer .len (x86). Auf dem
# IR-Weg ist `.length` auf `int64[]` NICHT umgesetzt (laut, #2134) -- Restproblem,
# daher nur x86 hier.
pruefe "array_feld_len_unveraendert" "3 3" '
import std.io;
fn main(): int64 {
  var o: int64[] := [1, 2, 3];
  var n: int64 := o.len;
  var m: int64 := o.length;
  Print(n); PrintLn(""c); Print(m); PrintLn(""c);
  return 0;
}' "x86"
# cap(a) auf parallel Array: x86 laut (#3237); arm64/riscv melden den Namen selbst.
printf '%s' 'import std.io;
fn main(): int64 {
  var a: parallel Array<f64> := parallel Array<f64>(8);
  var c: int64 := cap(a);
  Print(c); PrintLn(""c);
  return 0;
}' > "$TMP/cb.lyx"
if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/cb.lyx" -o "$TMP/cb") >"$TMP/cb.log" 2>&1; then
  no "parallel_cap_builtin_abgewiesen [x86]" "uebersetzt, obwohl cap(a) auf parallel Array keinen Wert hat"
elif grep -q "keine Kapazitaet" "$TMP/cb.log"; then ok "parallel_cap_builtin_abgewiesen [x86]"
else no "parallel_cap_builtin_abgewiesen [x86]" "Meldung fehlt: $(head -1 "$TMP/cb.log")"; fi
# .cap gibt es nicht: sema weist es ab (auf jedem Ziel, gleiche Meldung).
abweist "parallel_feld_cap_abgewiesen" "keine Kapazitaet" '
import std.io;
fn main(): int64 {
  var a: parallel Array<f64> := parallel Array<f64>(8);
  var c: int64 := a.cap;
  PrintLn(c);
  return 0;
}'

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
