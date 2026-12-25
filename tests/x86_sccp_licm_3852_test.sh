#!/usr/bin/env bash
# tests/x86_sccp_licm_3852_test.sh -- #3852: x86-64 codiert ohne IR; die zwei
# messbaren Faelle aus #3153/#3154 stehen in codegen_x86.lyx auf dem AST:
#   (1) Bedingung ueber nie neu geschriebene int64/bool-Locals mit konstantem
#       Anfangswert -> toter Zweig weg;
#   (2) invariante Ganzzahlrechnung steht vor der innersten Schleife.
# Gemessen wird am Erzeugnis (--emit=obj, objdump), BEIDE SEITEN (was bleiben
# muss, bleibt), und der WERT -O2 gegen -O0.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/m.lyx" <<'LYX'
fn tot(x: int64): int64 {
  var mode: int64 := 2;
  if (mode == 2) { return x + 1; }
  return x * 1000 + 77;
}
fn param(x: int64, mode: int64): int64 {
  if (mode == 2) { return x + 1; }
  return x * 1000 + 77;
}
fn neu(x: int64): int64 {
  var mode: int64 := 2;
  if (x > 100) { mode := 3; }
  if (mode == 2) { return x + 1; }
  return x * 1000 + 77;
}
fn adr(x: int64): int64 {
  var mode: int64 := 2;
  var p: int64 := @mode;
  poke64(p, x);
  if (mode == 2) { return x + 1; }
  return x * 1000 + 77;
}
fn vol(x: int64): int64 {
  @volatile var mode: int64 := 2;
  if (mode == 2) { return x + 1; }
  return x * 1000 + 77;
}
fn dztot(x: int64): int64 {
  var z: int64 := 0;
  var m: int64 := 1;
  if (m == 2) { return x / z; }
  return x + 5;
}
fn inv(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) { s := s + a * b; i := i + 1; }
  return s;
}
fn var_(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) { s := s + a * b; b := b + 1; i := i + 1; }
  return s;
}
fn zeig(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  var p: int64 := @b;
  while (i < n) { s := s + a * b; poke64(p, b + 2); i := i + 1; }
  return s;
}
fn teil(n: int64, a: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) { s := s + (a * 5 + 3) / 7 + a % 4; i := i + 1; }
  return s;
}
fn tvar(n: int64, a: int64, d: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) { s := s + a / d; i := i + 1; }
  return s;
}
fn u(n: int64, a: uint64, b: uint64): uint64 {
  var s: uint64 := 0 as uint64; var i: int64 := 0;
  while (i < n) { s := s + (a * b) / (3 as uint64); i := i + 1; }
  return s;
}
fn fuer(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0;
  for i := 0 to n do { s := s + a * b + i; }
  for j in 0..n { s := s + (a - b) * (a + b) + j; }
  var k: int64 := 0;
  repeat { s := s + a * b * 3; k := k + 1; } until (k >= n);
  return s;
}
fn geschachtelt(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) {
    var j: int64 := 0;
    while (j < n) {
      if (j == 1) { j := j + 1; continue; }
      if (j == 5) { break; }
      s := s + a * b + i * b + j * a; j := j + 1;
    }
    i := i + 1;
  }
  return s;
}
// #4029: aeussere Schleife, uint64 mit hohem Bit, f64, schmale Breiten, bool.
fn aussen(n: int64, a: int64, b: int64): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < n) {
    var j: int64 := 0;
    while (j < n) { s := s + j; j := j + 1; }
    s := s + a * b; i := i + 1;
  }
  return s;
}
fn hoch(n: int64, a: int64): uint64 {
  var u: uint64 := (a - 9) as uint64; var s: uint64 := 0 as uint64;
  for i := 0 to n do { s := s + (u * 3) / 7 + (u * 5) % 11 + (u >> 3) * 3; if ((u * 3) > (100 as uint64)) { s := s + (1 as uint64); } }
  return s;
}
fn gleit(n: int64, a: int64, b: int64): int64 {
  var x: f64 := a as f64 * 0.1; var y: f64 := b as f64 / 3.0; var s: f64 := 0.0;
  for i := 0 to n do { s := s + x * y / (y * y + 1.0) + (i as f64) * x; }
  return (s * 1000.0) as int64;
}
fn schmal(n: int64, a: int64, b: int64): int64 {
  var p: int32 := a as int32; var q: int8 := b as int8; var w: uint16 := (a * 700) as uint16; var s: int64 := 0;
  for i := 0 to n do { s := s + p * q + w * w * p; }
  return s;
}
// Literalrechnung in einer Closure im Schleifenrumpf gehoert in DEREN Rahmen.
fn abschluss(n: int64): int64 {
  var s: f64 := 0.0;
  for i := 0 to n do {
    var f: fn(int64): f64 := fn(x: int64): f64 { var y: f64 := 2.0 * 3.0 + 1.0; return y; };
    s := s + f(i);
  }
  return (s * 10.0) as int64;
}
fn schatten(x: int64): int64 {
  var m: int64 := 1;
  var r: int64 := 0;
  if (x > 0) { var m2: int64 := 2; if (m2 == 2) { r := 1; } }
  if (m == 1) { r := r + 10; }
  return r;
}
fn main(): int64 {
  var h: int64 := 0;
  var ns: [5]int64;
  ns[0] := 0; ns[1] := 1; ns[2] := 2; ns[3] := 7; ns[4] := 200;
  var vs: [5]int64;
  vs[0] := 0; vs[1] := 1; vs[2] := 0 - 1; vs[3] := 5; vs[4] := 0 - 9;
  var x: int64 := 0;
  while (x < 5) {
    var y: int64 := 0;
    while (y < 5) {
      var z: int64 := 0;
      while (z < 5) {
        var n: int64 := ns[x]; var a: int64 := vs[y]; var b: int64 := vs[z];
        h := h * 31 + tot(a) + param(a, b) + neu(a) + adr(b) + vol(a) + dztot(a) + schatten(a);
        h := h * 31 + inv(n, a, b) + var_(n, a, b) * 3 + zeig(n, a, b) * 5 + teil(n, a) * 7;
        h := h * 31 + tvar(n, a, 0 - 3) + (u(n, a as uint64, b as uint64) as int64);
        h := h * 31 + fuer(n, a, b) + geschachtelt(n % 8, a, b);
        h := h * 31 + aussen(n % 9, a, b) + (hoch(n % 9, a) as int64) * 3 + gleit(n % 9, a, b) * 5 + schmal(n % 9, a, b) * 7 + abschluss(n % 9);
        z := z + 1;
      }
      y := y + 1;
    }
    x := x + 1;
  }
  PrintInt(h); PrintLn();
  return 0;
}
LYX

for o in -O0 -O2; do
  "$LYXC" --std-path="$ROOT" $o "$TMP/m.lyx" -o "$TMP/x$o" > "$TMP/log" 2>&1 || no "uebersetzt $o" "$(tail -3 "$TMP/log")"
done
soll="$("$TMP/x-O0")"; ist="$("$TMP/x-O2")"
[ -n "$soll" ] && [ "$soll" = "$ist" ] && ok "Wert -O2 = -O0 ($ist)" || no "Wert" "-O0 '$soll' -O2 '$ist'"

"$LYXC" --std-path="$ROOT" -O2 --emit=obj "$TMP/m.lyx" -o "$TMP/m.o" > "$TMP/log" 2>&1 || no "obj" "$(tail -3 "$TMP/log")"
rumpf() { objdump -d --no-show-raw-insn "$TMP/m.o" | awk -v f="<$1>:" 'index($0,f){p=1;next} /^$/{p=0} p'; }
zahl() { rumpf "$1" | grep -cE "$2"; }
# imul zwischen Ziel und Quelle des Ruecksprungs (innerste Schleife = erster Ruecksprung)
imul_in_schleife() {
  rumpf "$1" | python3 -I -c '
import re,sys
L=[]
for l in sys.stdin:
    m=re.match(r"^\s*([0-9a-f]+):\t(\S+)\s*(.*)",l)
    if m: L.append((int(m.group(1),16),m.group(2),m.group(3)))
for a,mn,op in L:
    if mn=="jmp":
        t=int(op.split()[0],16)
        if t<a:
            print(sum(1 for x in L if t<=x[0]<=a and x[1]=="imul")); break
else: print("keine")
'
}

# 1. feste Bedingungen
[ "$(zahl tot cmp)" = 0 ] && ok "tot: kein Vergleich (Rest hinter dem return bleibt)" || no "tot" "$(rumpf tot)"
for f in param neu adr vol; do
  [ "$(zahl $f imul)" -gt 0 ] && [ "$(zahl $f 'cmp')" -gt 0 ] && ok "$f: Vergleich und beide Zweige bleiben" || no "$f" "zu viel entfernt"
done
[ "$(zahl dztot 'idiv|cmp')" = 0 ] && ok "dztot: x/0 im toten Zweig weg" || no "dztot" "$(rumpf dztot)"

# 2. Schleifeninvarianten
[ "$(imul_in_schleife inv)" = 0 ] && [ "$(zahl inv imul)" = 1 ] && ok "inv: a*b vor der Schleife" || no "inv" "in Schleife $(imul_in_schleife inv), gesamt $(zahl inv imul)"
for f in var_ zeig; do
  [ "$(imul_in_schleife $f)" -gt 0 ] && ok "$f: b aendert sich, a*b bleibt" || no "$f" "faelschlich gehoben"
done
[ "$(imul_in_schleife teil)" = 0 ] && ok "teil: Division/Modulo durch Konstante gehoben" || no "teil" "$(imul_in_schleife teil)"
[ "$(imul_in_schleife u)" = 0 ] && ok "u: uint64-Rechnung gehoben, Typ bleibt (#4029)" || no "u" "nicht gehoben"
rumpf tvar | grep -q idiv && ok "tvar: Division durch Variable bleibt" || no "tvar" "idiv fehlt"
# #4029: a*b der AEUSSEREN Schleife steht davor (kein imul zwischen Sprungziel und Ruecksprung).
imul_gesamt_in_schleifen() {
  rumpf "$1" | python3 -I -c '
import re,sys
L=[]
for l in sys.stdin:
    m=re.match(r"^\s*([0-9a-f]+):\t(\S+)\s*(.*)",l)
    if m: L.append((int(m.group(1),16),m.group(2),m.group(3)))
drin=set()
for a,mn,op in L:
    if mn=="jmp":
        t=int(op.split()[0],16)
        if t<a: drin.update(x[0] for x in L if t<=x[0]<=a and x[1]=="imul")
print(len(drin))
'
}
[ "$(imul_gesamt_in_schleifen aussen)" = 0 ] && ok "aussen: a*b vor der aeusseren Schleife" || no "aussen" "$(imul_gesamt_in_schleifen aussen)"
for f in gleit schmal; do
  [ "$(rumpf $f | grep -cE 'mulsd|imul')" -gt 0 ] && ok "$f: Rechnung vorhanden" || no "$f" "leer"
done
# Teiler 0 bei n = 0 darf nichts abbrechen
printf 'fn t(n: int64, a: int64, d: int64): int64 { var s: int64 := 0; var i: int64 := 0; while (i < n) { s := s + a / d; i := i + 1; } return s; }\nfn main(): int64 { return t(0, 5, 0) + 3; }\n' > "$TMP/z.lyx"
"$LYXC" -O2 "$TMP/z.lyx" -o "$TMP/z" > /dev/null 2>&1; "$TMP/z"; r=$?
[ "$r" = 3 ] && ok "a/0 in nie betretener Schleife: kein Abbruch" || no "a/0" "rc=$r"

echo "---- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
