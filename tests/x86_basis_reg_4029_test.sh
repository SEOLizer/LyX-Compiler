#!/usr/bin/env bash
# tests/x86_basis_reg_4029_test.sh -- #4029: x86 laedt die Basisadresse eines in
# der Schleife indizierten Arrays einmal davor in ein freies Register (r12..r15).
# Werte gegen -O0, Befehlsfolge am Erzeugnis, und die Faelle, in denen der
# Zeiger wechseln kann (dann wird nicht gehoben).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$ROOT/tests/lib/lyxc_guard.sh"; . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$T/k.lyx" <<'LYX'
import std.io;
var g: [16]int64;
var h: [16]int64;
var d: int64[];
fn tausch() { g := h; }
fn neu() { var x: int64[] := [100, 200, 300]; d := x; }

fn lokal(n: int64): int64 {
  var a: [16]int64; var i: int64 := 0; var s: int64 := 0;
  while (i < n) { a[i] := i * 3; i := i + 1; }
  i := 0;
  while (i < n) { s := s + a[i]; i := i + 1; }
  return s;
}
fn param(x: int64[]): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < len(x)) { if (x[i] == 3) { i := i + 1; continue; } if (x[i] == 6) { break; } s := s + x[i]; i := i + 1; }
  return s;
}
fn global(n: int64): int64 {
  var i: int64 := 0; var s: int64 := 0;
  while (i < n) { g[i] := i + 1; i := i + 1; }
  for j := 0 to n - 1 do { s := s * 3 + g[j]; }
  return s;
}
fn viele(n: int64): int64 {
  var a: [8]int64; var b: [8]int64; var c: [8]int64; var e: [8]int64; var f: [8]int64; var q: [8]int8;
  var i: int64 := 0;
  while (i < n) { a[i] := i; b[i] := a[i] + 1; c[i] := b[i] + 1; e[i] := c[i] + 1; f[i] := e[i] + 1; q[i] := (f[i] * 40) as int8; i := i + 1; }
  return a[7] + b[7] * 10 + c[7] * 100 + e[7] * 1000 + f[7] * 10000 + q[7] * 100000;
}
fn geschachtelt(n: int64): int64 {
  var a: [8]int64; var b: [8]int64; var s: int64 := 0; var i: int64 := 0;
  while (i < n) {
    a[i] := i;
    var j: int64 := 0;
    while (j < n) { b[j] := a[i] * j; s := s + b[j]; j := j + 1; }
    i := i + 1;
  }
  return s;
}
fn wechselt(n: int64): int64 {
  var a: [4]int64; var b: [4]int64; var s: int64 := 0; var i: int64 := 0;
  a[0] := 1; b[0] := 50;
  while (i < n) { s := s * 100 + a[0]; a := b; i := i + 1; }
  return s;
}
fn waechst(n: int64): int64 {
  var v: int64[] := [7]; var s: int64 := 0; var i: int64 := 0;
  while (i < n) { push(v, i); s := s + v[0] + v[i + 1]; i := i + 1; }
  return s;
}
fn gtausch(n: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  g[0] := 4; h[0] := 9;
  while (i < n) { s := s * 100 + g[0]; tausch(); i := i + 1; }
  return s;
}
fn gneu(n: int64): int64 {
  var x: int64[] := [1, 2, 3]; d := x;
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) { s := s * 1000 + d[0]; neu(); i := i + 1; }
  return s;
}
fn frueh(n: int64): int64 {
  var a: [8]int64; var i: int64 := 0;
  while (i < n) { a[i] := i + 5; if (i == 3) { return a[i]; } i := i + 1; }
  return 0;
}
fn rekursiv(t: int64): int64 {
  var a: [8]int64; var i: int64 := 0; var s: int64 := 0;
  while (i < 8) { a[i] := t * 10 + i; i := i + 1; }
  i := 0;
  while (i < 8) { s := s + a[i]; if (i == 2 && t > 0) { s := s + rekursiv(t - 1); } s := s + a[i]; i := i + 1; }
  return s;
}
// Nutzercode ohne sichtbaren Aufruf: Get hinter box[i], dispose
type Box = class { x: int64; fn Get(i: int64): int64 { g := h; return 0; } fn Destroy() { g := h; } };
fn gget(): int64 {
  var a: [16]int64; g := a; g[0] := 4; h[0] := 9; var box: Box := new Box(); var s: int64 := 0; var i: int64 := 0;
  while (i < 3) { s := s * 100 + g[0] + box[i]; i := i + 1; }
  return s;
}
fn gdispose(): int64 {
  var a: [16]int64; g := a; g[0] := 4; h[0] := 9; var box: Box := new Box(); var s: int64 := 0; var i: int64 := 0;
  while (i < 3) { s := s * 100 + g[0]; if (i == 0) { dispose box; } i := i + 1; }
  return s;
}
// Je Runde laeuft auch die Grenze bzw. der Schritt
fn grenze(): int64 { g := h; return 2; }
fn fgrenze(): int64 {
  var a: [16]int64; g := a; g[0] := 4; h[0] := 9; var s: int64 := 0;
  for j := 0 to grenze() do { s := s * 100 + g[0]; }
  return s;
}
fn fschritt(): int64 {
  var a: [16]int64; g := a; g[0] := 4; h[0] := 9; var s: int64 := 0;
  for i := 0; i < 3; i := i + grenze() - 1 { s := s * 100 + g[0]; }
  return s;
}
fn lschritt(): int64 {
  var a: [4]int64; var b: [4]int64; a[0] := 1; b[0] := 5; var s: int64 := 0; var i: int64 := 0;
  for k := 0; i < 3; a := b { s := s * 100 + a[0]; i := i + 1; }
  return s;
}
fn sschritt(): int64 {
  var k: int64 := 1; var s: int64 := 0; var i: int64 := 0;
  for m := 0; i < 3; k := k + 1 { s := s * 1000 + k * 3; i := i + 1; }
  return s;
}
fn p(v: int64) { PrintInt(v); PrintLn(); }
fn main(): int64 {
  var x: int64[] := [1, 2, 3, 4, 5, 6, 7];
  p(lokal(16)); p(lokal(0)); p(param(x)); p(global(16)); p(viele(8)); p(geschachtelt(8));
  p(wechselt(3)); p(waechst(40)); p(gtausch(3)); p(gneu(3)); p(frueh(8)); p(rekursiv(3));
  p(gget()); p(gdispose());
  p(fgrenze()); p(fschritt()); p(lschritt()); p(sschritt());
  return 0;
}
LYX
if "$LYXC" --std-path="$ROOT" -O0 "$T/k.lyx" -o "$T/k0" > "$T/log0" 2>&1 \
   && "$LYXC" --std-path="$ROOT" -O2 "$T/k.lyx" -o "$T/k2" > "$T/log2" 2>&1; then
  timeout 20 "$T/k0" > "$T/o0" 2>&1; r0=$?
  timeout 20 "$T/k2" > "$T/o2" 2>&1; r2=$?
  # wechselt: a zeigt ab Runde 2 auf b; gtausch/gneu: der Aufruf setzt das Feld neu
  printf '360\n0\n12\n' > "$T/kopf"
  [ $r0 = 0 ] && [ $r2 = 0 ] && cmp -s "$T/o0" "$T/o2" && head -3 "$T/o2" | cmp -s - "$T/kopf" \
    && [ "$(sed -n '7p;9p;10p;11p' "$T/o2" | tr '\n' ' ')" = "15050 40909 1100100 8 " ] \
    && [ "$(sed -n '13p;14p' "$T/o2" | tr '\n' ' ')" = "40909 40909 " ] \
    && [ "$(sed -n '15,18p' "$T/o2" | tr '\n' ' ')" = "90909 40909 10505 3006009 " ] \
    && ok "Werte: -O2 wie -O0, 18 Faelle" || no "Werte" "rc=$r0/$r2 $(diff "$T/o0" "$T/o2" | head -6 | tr '\n' ';') $(tr '\n' ' ' < "$T/o2")"
else no "k.lyx" "$(grep -i error "$T/log0" "$T/log2" | head -3)"; fi

# Befehlsfolge: in der Schleife `mov %r1X,%rax` statt des Ladens aus Rahmen/RIP.
if "$LYXC" --std-path="$ROOT" -O2 --emit=obj "$T/k.lyx" -o "$T/k.o" > /dev/null 2>&1; then
  objdump -d --no-show-raw-insn "$T/k.o" > "$T/dis"
  # je Funktion: Elementzugriffe, deren Basis aus dem Speicher bzw. aus dem Register kommt
  zaehl() {
    awk -v f="<$1>:" '$2==f {an=1; next} an && /^$/ {an=0} an' "$T/dis" | awk '
      /mov +[-0-9a-fx]*\(%r(bp|ip)\),%rax/ { q="S" }
      /mov +%r1[2-5],%rax/ { q="R" }
      /0x10\(%rax,%rbx/ { if (q=="R") r++; else s++ }
      END { printf "%d %d", s+0, r+0 }'
  }
  for fk in lokal param global; do
    read -r s r <<< "$(zaehl $fk)"
    [ "$s" = 0 ] && [ "$r" -ge 1 ] && ok "$fk: $r Zugriffe ueber das Basisregister, 0 aus dem Speicher" || no "$fk" "speicher=$s register=$r"
  done
  for fk in wechselt waechst gtausch gneu gget gdispose; do
    read -r s r <<< "$(zaehl $fk)"
    [ "$r" = 0 ] && ok "$fk: Zeiger wechselt, nicht gehoben" || no "$fk" "speicher=$s register=$r"
  done
else no "obj" "uebersetzt nicht"; fi

echo "---- $PASS PASS, $FAIL FAIL"
[ $FAIL = 0 ]
