#!/bin/bash
# tests/vlibm_2901_stufe3_test.sh -- #2901 Stufe 3: v_tanh_f64, v_atan2_f64, v_pow_f64 und die
# Erkennung von MxTanh in Schleifen.
# Gemessen wird der WERT: bitgleich zur skalaren Fassung (MxTanh / MxAtan2 / MxPow) auf dem
# ULP-Gitter aus tests/data/libm/ulp.kat, auf Sonderwertpaaren in jeder Bahn und im Nachlauf, auf
# Streuwerten (im Bereich des Kerns UND mit eingestreuten Sonderwerten), bei n = 0..9 und bei
# Ueberlappung (Ziel == Quelle, +8, -8, je Eingabefeld); dass der gepackte Kern auf x86 wirklich
# rechnet (Streubereich komplett, 8 von 8) und auf arm64/riscv nicht; die Erkennung beidseitig am
# Erzeugnis (lTanh traegt den Kern, die Schleife mit Hilfsvariable und MxSinh nicht);
# arm64/riscv64 (skalar, gemeinsamer IR-Weg) mit derselben Pruefsumme wie x86-64.
set -u
cd "$(dirname "$0")/.."
. "$(dirname "$0")/lib/qemu.sh"
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/v.lyx" <<'LYX'
import std.io;
import std.alloc;
import std.fs;
import std.mathx;
import std.vlibm;

con PUF: int64 := 2097152;
con MAXN: int64 := 4096;
var fehler: int64 := 0;
var zelle: int64 := 0;
var hsum: int64 := 0;
var foOp: int64 := 0;

fn ein(v: f64): int64 { pokef64(zelle, v); return peek64(zelle); }
fn aus(b: int64): f64 { poke64(zelle, b); return peekf64(zelle); }
fn istNaN(b: int64): bool { return (b & 0x7FFFFFFFFFFFFFFF) > 0x7FF0000000000000; }
// op 0 tanh(a), op 1 atan2(y = a, x = b), op 2 pow(x = a, y = b)
fn skalar(op: int64, a: int64, b: int64): int64 {
  if (op == 0) { return ein(MxTanh(aus(a))); }
  if (op == 1) { return ein(MxAtan2(aus(a), aus(b))); }
  return ein(MxPow(aus(a), aus(b)));
}
fn block(op: int64, e1: int64, e2: int64, a: int64, n: int64): void {
  if (op == 0) { v_tanh_f64(e1, a, n); return; }
  if (op == 1) { v_atan2_f64(e1, e2, a, n); return; }
  v_pow_f64(e1, e2, a, n);
}
fn kern(op: int64, e1: int64, e2: int64, a: int64, n: int64): int64 {
  if (op == 0) { return v_tanh_kern_f64(e1, a, n); }
  if (op == 1) { return v_atan2_kern_f64(e1, e2, a, n); }
  return v_pow_kern_f64(e1, e2, a, n);
}
fn merke(b: int64): void {
  var v: int64 := b;
  if (istNaN(v)) { v := 0x7FF8000000000000; }   // NaN-Vorzeichen ist je Ziel verschieden
  hsum := hsum * 1099511628211 + v;
}
fn melde(was: pchar, op: int64, x: int64, ist: int64, soll: int64): void {
  if (fehler < 8) {
    Print("FAIL "c); Print(was); Print(" op="c); PrintInt(op); Print(" x="c); PrintInt(x);
    Print(" ist="c); PrintInt(ist); Print(" soll="c); PrintIntLn(soll);
  }
  fehler := fehler + 1;
  if (op >= 0 && op < 3) { foOp := foOp + (1 << (op * 16)); }
}
// Block ueber [0..n) und jede Zahl bitgleich zur skalaren; Waechterwort danach.
fn gleich(was: pchar, op: int64, e1: int64, e2: int64, a: int64, n: int64): void {
  poke64(a + n * 8, 12345);
  block(op, e1, e2, a, n);
  var i: int64 := 0;
  while (i < n) {
    var x: int64 := peek64(e1 + i * 8);
    var s: int64 := skalar(op, x, peek64(e2 + i * 8));
    var y: int64 := peek64(a + i * 8);
    if (y != s) { melde(was, op, x, y, s); }
    merke(y);
    i := i + 1;
  }
  if (peek64(a + n * 8) != 12345) { melde("ueber n hinaus"c, op, n, 0, 0); }
}

fn hex(p: int64): int64 {
  var v: int64 := 0;
  var i: int64 := 0;
  while (i < 16) {
    var c: int64 := peek8(p + i) & 255;
    if (c <= 57) { v := v * 16 + c - 48; } else { v := v * 16 + c - 87; }
    i := i + 1;
  }
  return v;
}

// Zeilen "<name> <a> <b> <soll> <schranke>" aus ulp.kat; name wird Byte fuer Byte verglichen.
fn gitter(op: int64, name: pchar, e1: int64, e2: int64, a: int64, soll: int64, grenze: int64): void {
  var nl: int64 := StrLen(name);
  var puf: int64 := alloc(PUF);
  var fd: int64 := open("tests/data/libm/ulp.kat"c, 0, 0);
  var len: int64 := 0;
  var m: int64 := read(fd, puf, PUF);
  while (m > 0) { len := len + m; m := read(fd, puf + len, PUF - len); }
  close(fd);
  var n: int64 := 0;
  var p: int64 := 0;
  while (p < len) {
    var q: int64 := p;
    while ((peek8(puf + q) & 255) != 10) { q := q + 1; }
    var treffer: bool := (peek8(puf + p + nl) & 255) == 32;
    var k: int64 := 0;
    while (treffer && k < nl) { if ((peek8(puf + p + k) & 255) != (StrCharAt(name, k) & 255)) { treffer := false; } k := k + 1; }
    if (treffer) {
      poke64(e1 + n * 8, hex(puf + p + nl + 1));
      poke64(e2 + n * 8, hex(puf + p + nl + 18));
      poke64(soll + n * 8, hex(puf + p + nl + 35));
      var g: int64 := 0;
      var r: int64 := p + nl + 52;
      while (r < q) { var c: int64 := peek8(puf + r) & 255; if (c <= 57) { g := g * 16 + c - 48; } else { g := g * 16 + c - 87; } r := r + 1; }
      poke64(grenze + n * 8, g);
      n := n + 1;
    }
    p := q + 1;
  }
  if (n < 100) { melde("Gitter zu klein"c, op, n, 0, 0); return; }
  gleich("gitter"c, op, e1, e2, a, n);
  var i: int64 := 0;
  while (i < n) {
    var y: int64 := peek64(a + i * 8);
    var s: int64 := peek64(soll + i * 8);
    var gut: bool := y == s || (istNaN(y) && istNaN(s));
    if (!gut && !istNaN(y) && !istNaN(s) && ((y < 0) == (s < 0)) && (s & 0x7FFFFFFFFFFFFFFF) != 0) {
      var d: int64 := y - s;
      if (d < 0) { d := 0 - d; }
      gut := d <= peek64(grenze + i * 8);
    }
    if (!gut) { melde("ulp"c, op, peek64(e1 + i * 8), y, s); }
    i := i + 1;
  }
  gleich("gitter+1"c, op, e1 + 8, e2 + 8, a, n - 1);   // jede Zahl in der anderen Bahn
  Print("GITTER "c); PrintInt(op); Print(" "c); PrintIntLn(n);
}

var z: int64 := 88172645463325252;
fn zuf(): f64 {   // [0, 1)
  z := z * 6364136223846793005 + 1442695040888963407;
  return (((z >> 33) & 1073741823) as f64) / 1073741824.0;
}
fn vz(): f64 { if (zuf() < 0.5) { return 1.0; } return 0.0 - 1.0; }

// Belegung im Bereich des Kerns (art 0) bzw. mit eingestreuten Sonderwerten und Randlagen (art 1).
fn fuell(op: int64, e1: int64, e2: int64, n: int64, art: int64, so: int64, nso: int64): void {
  var i: int64 := 0;
  while (i < n) {
    var u: f64 := zuf(); var w: f64 := zuf();
    var a1: f64 := 0.0; var b1: f64 := 0.0;
    if (op == 0) { a1 := vz() * MxExp(0.0 - 18.4 + u * 21.38); }                      // 1e-8 .. 20
    if (op == 1) { a1 := vz() * MxExp(0.0 - 20.0 + u * 40.0); b1 := vz() * MxExp(0.0 - 20.0 + w * 40.0); }
    if (op == 2) {
      a1 := MxExp(0.0 - 30.0 + u * 60.0); b1 := w * 20.0 - 10.0;                       // y nicht ganzzahlig
      if ((i & 3) == 3) { a1 := 0.95 + 0.1 * u; var ki: int64 := (w * 1000.0) as int64; b1 := (65.0 + (ki as f64)) * vz(); }   // grosse ganze y
    }
    if (art == 1) {
      var r: f64 := zuf();
      if (r < 0.06) { a1 := aus(peek64(so + (((zuf() * (nso as f64)) as int64) % nso) * 8)); }
      else if (r < 0.12) { b1 := aus(peek64(so + (((zuf() * (nso as f64)) as int64) % nso) * 8)); }
      else if (r < 0.2 && op == 0) { a1 := vz() * (u * 40.0); }                         // quer ueber 20
      else if (r < 0.2 && op == 2) { var kj: int64 := (w * 140.0) as int64; b1 := (kj - 70) as f64; }       // ganzzahlig, auch |y| <= 64
      else if (r < 0.2 && op == 1) { b1 := b1 * 1.0e-50; a1 := a1 * 1.0e50; }
    }
    pokef64(e1 + i * 8, a1); pokef64(e2 + i * 8, b1);
    i := i + 1;
  }
}

fn main(): int64 {
  zelle := alloc(8);
  var e1: int64 := alloc(MAXN * 8 + 64);
  var e2: int64 := alloc(MAXN * 8 + 64);
  var a: int64 := alloc(MAXN * 8 + 64);
  var soll: int64 := alloc(MAXN * 8);
  var grenze: int64 := alloc(MAXN * 8);
  gitter(0, "tanh"c, e1, e2, a, soll, grenze);
  gitter(1, "atan2"c, e1, e2, a, soll, grenze);
  gitter(2, "pow"c, e1, e2, a, soll, grenze);

  // Sonderwerte: je Paar in Bahn 0, Bahn 1 und im Nachlauf, daneben Fuellwerte im Kernbereich.
  var so: int64 := alloc(8 * 32);
  var nso: int64 := 0;
  poke64(so + nso * 8, 0x7FF8000000000123); nso := nso + 1;
  poke64(so + nso * 8, 0xFFF8000000000000); nso := nso + 1;
  poke64(so + nso * 8, 0x7FF0000000000000); nso := nso + 1;
  poke64(so + nso * 8, 0xFFF0000000000000); nso := nso + 1;
  poke64(so + nso * 8, 0); nso := nso + 1;
  poke64(so + nso * 8, 0x8000000000000000); nso := nso + 1;
  poke64(so + nso * 8, 1); nso := nso + 1;                       // kleinste Subnormale
  poke64(so + nso * 8, ein(1.0)); nso := nso + 1;
  poke64(so + nso * 8, ein(-1.0)); nso := nso + 1;
  poke64(so + nso * 8, ein(2.0)); nso := nso + 1;
  poke64(so + nso * 8, ein(-2.0)); nso := nso + 1;
  poke64(so + nso * 8, ein(0.5)); nso := nso + 1;
  poke64(so + nso * 8, ein(-0.5)); nso := nso + 1;
  poke64(so + nso * 8, ein(1.0e-8)); nso := nso + 1;             // Rand tanh
  poke64(so + nso * 8, ein(9.999999999999999e-9)); nso := nso + 1;
  poke64(so + nso * 8, ein(20.0)); nso := nso + 1;
  poke64(so + nso * 8, ein(20.000000000000004)); nso := nso + 1;
  poke64(so + nso * 8, ein(64.0)); nso := nso + 1;               // Rand pow (ganzzahlig)
  poke64(so + nso * 8, ein(65.0)); nso := nso + 1;
  poke64(so + nso * 8, ein(-64.5)); nso := nso + 1;
  poke64(so + nso * 8, ein(1.0e9)); nso := nso + 1;
  poke64(so + nso * 8, ein(1.5e9)); nso := nso + 1;
  poke64(so + nso * 8, ein(2.2250738585072014e-308)); nso := nso + 1;
  poke64(so + nso * 8, ein(2.225073858507201e-308)); nso := nso + 1;
  poke64(so + nso * 8, ein(1.7976931348623157e308)); nso := nso + 1;
  poke64(so + nso * 8, ein(1.0e-300)); nso := nso + 1;
  poke64(so + nso * 8, ein(1.0e300)); nso := nso + 1;
  poke64(so + nso * 8, ein(3.0)); nso := nso + 1;
  poke64(so + nso * 8, ein(0.7071067811865476)); nso := nso + 1;
  poke64(so + nso * 8, ein(1.0000000000000002)); nso := nso + 1;
  var op: int64 := 0;
  while (op < 3) {
    var w1: int64 := 0;
    while (w1 < nso) {
      var w2: int64 := 0;
      if (op == 0) { w2 := nso - 1; }
      while (w2 < nso) {
        var pos: int64 := 0;
        while (pos < 3) {
          fuell(op, e1, e2, 3, 0, so, nso);
          poke64(e1 + pos * 8, peek64(so + w1 * 8));
          if (op != 0) { poke64(e2 + pos * 8, peek64(so + w2 * 8)); }
          gleich("sonder"c, op, e1, e2, a, 3);
          pos := pos + 1;
        }
        w2 := w2 + 1;
      }
      w1 := w1 + 1;
    }
    // Feldlaengen, die kein Vielfaches der Bahnzahl sind.
    var n: int64 := 0;
    while (n <= 9) { fuell(op, e1, e2, 16, 0, so, nso); gleich("laenge"c, op, e1, e2, a, n); n := n + 1; }
    op := op + 1;
  }

  // Streuwerte: Kernbereich (der Kern muss jedes Paar rechnen: Rueckgabe n) und mit Sonderwerten.
  var kc: int64 := alloc(24);
  poke64(kc, 0); poke64(kc + 8, 0); poke64(kc + 16, 0);
  var runde: int64 := 0;
  while (runde < 40) {
    op := 0;
    while (op < 3) {
      fuell(op, e1, e2, 1024, 0, so, nso);
      gleich("streu"c, op, e1, e2, a, 1024);
      poke64(kc + op * 8, peek64(kc + op * 8) + kern(op, e1, e2, a, 1024));
      fuell(op, e1, e2, 1024, 1, so, nso);
      gleich("streu+sonder"c, op, e1, e2, a, 1024);
      op := op + 1;
    }
    runde := runde + 1;
  }
  Print("KERNSTREU "c); PrintInt(peek64(kc)); Print(" "c); PrintInt(peek64(kc + 8)); Print(" "c); PrintIntLn(peek64(kc + 16));

  // Ueberlappung: Referenz ist die elementweise Vorwaertsschleife. Ziel liegt im ersten
  // Eingabefeld (art 0) bzw. im zweiten (art 1) um d Byte verschoben.
  var b1: int64 := alloc(512);
  var b2: int64 := alloc(512);
  var r1: int64 := alloc(512);
  var r2: int64 := alloc(512);
  var vers: int64 := alloc(32);
  poke64(vers, 0); poke64(vers + 8, 8); poke64(vers + 16, 0 - 8); poke64(vers + 24, 12);
  op := 0;
  while (op < 3) {
    var art: int64 := 0;
    while (art < 2) {
      if (op == 0 && art == 1) { art := 2; }
      if (art < 2) {
        var v: int64 := 0;
        while (v < 4) {
          var d: int64 := peek64(vers + v * 8);
          fuell(op, b1, b2, 32, 0, so, nso);
          memcpy(r1, b1, 256); memcpy(r2, b2, 256);
          var i: int64 := 0;
          var bz: int64 := b1; var rz: int64 := r1;
          if (art == 1) { bz := b2; rz := r2; }
          while (i < 17) { poke64(rz + 64 + d + i * 8, skalar(op, peek64(r1 + 64 + i * 8), peek64(r2 + 64 + i * 8))); i := i + 1; }
          block(op, b1 + 64, b2 + 64, bz + 64 + d, 17);
          i := 0;
          while (i < 32 * 8) {
            if (peek8(b1 + i) != peek8(r1 + i) || peek8(b2 + i) != peek8(r2 + i)) { melde("ueberlappung"c, op, d, i, art); i := 32 * 8; }
            i := i + 1;
          }
          v := v + 1;
        }
        art := art + 1;
      }
    }
    op := op + 1;
  }
  Print("HASH "c); PrintIntLn(hsum);

  // Rechnet der gepackte Kern? (nur x86-64: 8 von 8; sonst 0)
  fuell(0, e1, e2, 8, 0, so, nso); var k0: int64 := v_tanh_kern_f64(e1, a, 8);
  fuell(1, e1, e2, 8, 0, so, nso); var k1: int64 := v_atan2_kern_f64(e1, e2, a, 8);
  fuell(2, e1, e2, 8, 0, so, nso); var k2: int64 := v_pow_kern_f64(e1, e2, a, 8);
  Print("KERN "c); PrintInt(k0); Print(" "c); PrintInt(k1); Print(" "c); PrintIntLn(k2);
  if (fehler == 0) { PrintLn("ALL PASS"c); }
  Print("FEHLER "c); PrintIntLn(fehler);
  Print("JE-OP "c); PrintInt(foOp & 65535); Print(" "c); PrintInt((foOp >> 16) & 65535); Print(" "c); PrintIntLn((foOp >> 32) & 65535);
  return 0;
}
LYX

lauf() { # ziel emulator kern-erwartet streu-erwartet
  if ! "$LYXC" --std-path=. --target=$1 "$T/v.lyx" -o "$T/v_$1" > "$T/c.$1" 2>&1; then
    nok "$1: uebersetzt nicht" "$(grep -m3 -i error "$T/c.$1" | tr '\n' ' ')"; return; fi
  (ulimit -v 8000000; timeout 900 $2 "$T/v_$1" > "$T/$1.txt" 2>&1); rm -f qemu_*.core
  if grep -q '^ALL PASS' "$T/$1.txt" && grep -qx "KERN $3 $3 $3" "$T/$1.txt" && grep -qx "KERNSTREU $4" "$T/$1.txt"; then
    ok "$1: tanh/atan2/pow bitgleich zur skalaren, ULP-Schranke, Kern $3/8, Streubereich $4"
  else nok "$1" "$( (grep -m3 -E 'FAIL|KERN' "$T/$1.txt"; grep -E 'JE-OP' "$T/$1.txt") | tr '\n' ' ')"; fi
}
lauf x86_64 "" 8 "40960 40960 40960"
for Z in arm64 riscv; do
  EMU="$QEMU_ARM64"; [ "$Z" = riscv ] && EMU="$QEMU_RISCV64"
  if [ -z "$EMU" ] || ! command -v ${EMU%% *} > /dev/null 2>&1; then echo "SKIP $Z: kein Emulator"; continue; fi
  lauf $Z "$EMU" 0 "0 0 0"
  if [ -f "$T/$Z.txt" ] && cmp -s <(grep -E '^(HASH|GITTER)' "$T/x86_64.txt") <(grep -E '^(HASH|GITTER)' "$T/$Z.txt"); then ok "$Z: Ergebnisse gleich x86-64"; else nok "$Z: Pruefsumme weicht von x86-64 ab"; fi
done

# win64: derselbe Kern unter wine (PE, andere ABI drumherum).
if command -v wine > /dev/null 2>&1; then
  if "$LYXC" --std-path=. --target=win64 "$T/v.lyx" -o "$T/v.exe" > "$T/c.win" 2>&1; then
    WINEDEBUG=-all timeout 300 wine "$T/v.exe" 2>/dev/null | tr -d '\r' > "$T/win.txt"
    if grep -q '^ALL PASS' "$T/win.txt" && cmp -s <(grep -E '^(HASH|GITTER|KERN)' "$T/x86_64.txt") <(grep -E '^(HASH|GITTER|KERN)' "$T/win.txt"); then ok "win64: wie x86-64"; else nok "win64" "$(grep -m3 FAIL "$T/win.txt" | tr '\n' ' ')"; fi
  else nok "win64: uebersetzt nicht" "$(grep -m3 -i error "$T/c.win" | tr '\n' ' ')"; fi
else echo "SKIP win64: kein wine"; fi

# Erkennung: MxTanh in der while-Schleife wird auf den Kern gelegt (cg_vfErkennen), bitgleich zur
# Schleife mit Hilfsvariable, die der Erkenner nicht trifft; Ziel == Quelle / +8 / -8 / Sonderwerte.
cat > "$T/e.lyx" <<'LYX'
import std.io;
import std.alloc;
import std.mathx;

var hsum: int64 := 0;
fn merke(b: int64): void {
  var v: int64 := b;
  if ((v & 0x7FFFFFFFFFFFFFFF) > 0x7FF0000000000000) { v := 0x7FF8000000000000; }
  hsum := hsum * 1099511628211 + v;
}
fn lTanh(a: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { pokef64(c + i * 8, MxTanh(peekf64(a + i * 8))); i := i + 1; }
}
fn rTanh(a: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { var nix: int64 := 0; var x: f64 := peekf64(a + i * 8); pokef64(c + i * 8, MxTanh(x)); i := i + 1; }
}
fn lSinh(a: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { pokef64(c + i * 8, MxSinh(peekf64(a + i * 8))); i := i + 1; }
}
var fehler: int64 := 0;
fn fuell(p: int64, n: int64, sp: int64): void {
  var i: int64 := 0;
  var s: int64 := 88172645463325252 + sp;
  while (i < n) {
    s := s * 6364136223846793005 + 1442695040888963407;
    var m: int64 := (s >> 11) & 0xFFFFFFFFFFFFF;
    pokef64(p + i * 8, ((m as f64) / 4503599627370496.0) * 44.0 - 22.0);
    if (sp % 3 == 1 && i % 7 == 0) { pokef64(p + i * 8, ((m as f64) / 4503599627370496.0) * 1.0e-7); }
    i := i + 1;
  }
  if (sp > 0 && n > 0) {
    var k: int64 := sp % n;
    if (sp % 5 == 0) { pokef64(p + k * 8, 0.0); poke64(p + ((k + 3) % n) * 8, 0x8000000000000000); }
    if (sp % 5 == 1) { poke64(p + k * 8, 0x7FF8000000000000); }
    if (sp % 5 == 2) { poke64(p + k * 8, 0xFFF0000000000000); }
    if (sp % 5 == 3) { pokef64(p + k * 8, 1.0e300); }
  }
}
fn vergleich(n: int64, sp: int64, art: int64): void {
  var ein: int64 := alloc(8 * (n + 8));
  var u: int64 := alloc(8 * (n + 16));
  var v: int64 := alloc(8 * (n + 16));
  fuell(ein, n, sp);
  memcpy(u + 8, ein, n * 8); memcpy(v + 8, ein, n * 8);
  var x: int64 := u + 8; var y: int64 := v + 8;
  if (art == 0) { lTanh(ein, u, n); rTanh(ein, v, n); x := u; y := v; }
  if (art == 1) { lTanh(x, x, n); rTanh(y, y, n); }
  if (art == 2) { lTanh(x, x + 8, n - 1); rTanh(y, y + 8, n - 1); }
  if (art == 3) { lTanh(x, x - 8, n); rTanh(y, y - 8, n); x := x - 8; y := y - 8; }
  var i: int64 := 0;
  while (i < n) {
    var p: int64 := peek64(x + i * 8);
    var q: int64 := peek64(y + i * 8);
    if (p != q && ((p & 0x7FFFFFFFFFFFFFFF) <= 0x7FF0000000000000 || (q & 0x7FFFFFFFFFFFFFFF) <= 0x7FF0000000000000)) {
      if (fehler < 8) { Print("FAIL n="c); PrintInt(n); Print(" art="c); PrintInt(art); Print(" i="c); PrintInt(i); Print(" ist="c); PrintInt(p); Print(" soll="c); PrintIntLn(q); }
      fehler := fehler + 1;
    }
    merke(p);
    i := i + 1;
  }
}
fn main(): int64 {
  var art: int64 := 0;
  while (art < 4) {
    var n: int64 := 0;
    while (n < 12) {
      var sp: int64 := 0;
      while (sp < 12) { vergleich(n, sp, art); sp := sp + 1; }
      n := n + 1;
    }
    vergleich(1000, 0, art); vergleich(1001, 7, art); vergleich(999, 503, art);
    art := art + 1;
  }
  var d: int64 := alloc(160);
  lSinh(d, d, 0);
  Print("FEHLER "c); PrintIntLn(fehler);
  Print("HASH "c); PrintIntLn(hsum);
  return 0;
}
LYX
if "$LYXC" --std-path=. "$T/e.lyx" -o "$T/e_x" > "$T/c.x" 2>&1; then
  (ulimit -v 8000000; timeout 300 "$T/e_x" > "$T/ex.txt" 2>&1)
  if grep -q '^FEHLER 0$' "$T/ex.txt"; then ok "Erkennung MxTanh: bitgleich zur unerkannten Schleife (n 0..11/1000, Ziel==Quelle, +8, -8, Sonderwerte)"; else nok "Erkennung Vergleich" "$(head -5 "$T/ex.txt")"; fi
else nok "Erkennung Uebersetzung" "$(head -5 "$T/c.x")"; fi
# Erzeugnis, beidseitig: die ersten 24 Byte des Tanh-Kerns stehen genau EINMAL im Erzeugnis (lTanh),
# rTanh (int64-Deklaration vorweg; #3866 erkennt Hilfsvariablen) und lSinh tragen ihn nicht.
ktanh=$(sed -n 's/.*vlibmTanhBytes(): pchar { return "\([0-9a-f]\{48\}\).*/\1/p' src/backend/vlibm_kern.lyx)
nt=$(xxd -p "$T/e_x" 2>/dev/null | tr -d '\n' | grep -o "$ktanh" | wc -l)
if [ -n "$ktanh" ] && [ "$nt" = 1 ]; then ok "Erzeugnis: Tanh-Kern 1x (lTanh); rTanh/MxSinh-Schleife ohne"; else nok "Erzeugnis" "tanh=$nt (soll 1)"; fi
hx=$(grep '^HASH' "$T/ex.txt")
for zz in arm64:"$QEMU_ARM64" riscv64:"$QEMU_RISCV64"; do
  t=${zz%%:*}; q=${zz#*:}
  if [ -z "$q" ]; then echo "HINWEIS $t: kein qemu"; continue; fi
  if "$LYXC" --std-path=. --target=$t "$T/e.lyx" -o "$T/e_$t" > "$T/c.$t" 2>&1; then
    h=$( (ulimit -v 8000000; timeout 900 $q "$T/e_$t" 2>&1) | grep -E '^(HASH|FEHLER)' | tr '\n' ' '); rm -f qemu_*.core
    if [ "$h" = "FEHLER 0 $hx " ]; then ok "$t: Erkennung, gleiche Pruefsumme wie x86-64"; else nok "$t Erkennung" "$h gegen $hx"; fi
  else nok "$t Uebersetzung" "$(head -3 "$T/c.$t")"; fi
done

# lyxos: die Kernbytes stehen im Abbild (dieselben wie x86-64).
if "$LYXC" --std-path=. --target=lyxos "$T/v.lyx" -o "$T/v_lyxos" > "$T/c.lyxos" 2>&1; then
  python3 -I -c 'import sys; d=open(sys.argv[1],"rb").read(); sys.stdout.write(b"".join(d[k+64:k+4096] for k in range(0,len(d),4096)).hex())' "$T/v_lyxos" > "$T/ly.hex"
  xxd -p "$T/v_x86_64" | tr -d '\n' > "$T/x.hex"
  fehlt=0
  for f in Tanh Atan2 Pow; do
    b=$(sed -n "s/.*vlibm${f}Bytes(): pchar { return \"\([0-9a-f]*\)\"c; }.*/\1/p" src/backend/vlibm_kern.lyx)
    [ -n "$b" ] && grep -q "$b" "$T/ly.hex" && grep -q "$b" "$T/x.hex" || fehlt=1
  done
  [ $fehlt = 0 ] && ok "lyxos und x86-64: Kerne tanh/atan2/pow im Abbild" || nok "Kernbytes fehlen im Abbild"
else
  nok "lyxos: uebersetzt nicht" "$(grep -m3 -i error "$T/c.lyxos" | tr '\n' ' ')"
fi

echo "$PASS PASS, $FAIL FAIL"; [ "$FAIL" = 0 ]
