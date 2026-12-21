#!/bin/bash
# tests/vlibm_2901_test.sh -- #2901: v_sin_f64 / v_cos_f64 / v_exp_f64.
# Gemessen wird der WERT: bitgleich zur skalaren Fassung (Gitter, Sonderwerte
# in jeder Bahn und im Nachlauf, Streuwerte, Ueberlappung) und in der
# ULP-Schranke gegen die mpmath-Sollwerte aus tests/data/libm/ulp.kat; dazu
# bytegleich ueber x86-64, arm64 und riscv, und dass der gepackte Kern auf x86
# wirklich rechnet (auf den anderen Zielen nicht).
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

fn ein(v: f64): int64 { pokef64(zelle, v); return peek64(zelle); }
fn aus(b: int64): f64 { poke64(zelle, b); return peekf64(zelle); }
fn istNaN(b: int64): bool { return (b & 0x7FFFFFFFFFFFFFFF) > 0x7FF0000000000000; }
fn skalar(op: int64, b: int64): int64 {
  if (op == 0) { return ein(MxSin(aus(b))); }
  if (op == 1) { return ein(MxCos(aus(b))); }
  if (op == 2) { return ein(MxExp(aus(b))); }
  return ein(MxLog(aus(b)));
}
fn block(op: int64, e: int64, a: int64, n: int64): void {
  if (op == 0) { v_sin_f64(e, a, n); return; }
  if (op == 1) { v_cos_f64(e, a, n); return; }
  if (op == 2) { v_exp_f64(e, a, n); return; }
  v_log_f64(e, a, n);
}
// Zielunabhaengige Pruefsumme (NaN-Vorzeichen unterscheidet sich je Ziel).
fn merke(b: int64): void {
  var v: int64 := b;
  if (istNaN(v)) { v := 0x7FF8000000000000; }
  hsum := hsum * 1099511628211 + v;
}
fn melde(was: pchar, op: int64, x: int64, ist: int64, soll: int64): void {
  if (fehler < 8) {
    Print("FAIL "c); Print(was); Print(" op="c); PrintInt(op); Print(" x="c); PrintInt(x);
    Print(" ist="c); PrintInt(ist); Print(" soll="c); PrintIntLn(soll);
  }
  fehler := fehler + 1;
}
// Block ueber e[0..n) und jede Zahl bitgleich zur skalaren; Waechterwort danach.
fn gleich(was: pchar, op: int64, e: int64, a: int64, n: int64): void {
  poke64(a + n * 8, 12345);
  block(op, e, a, n);
  var i: int64 := 0;
  while (i < n) {
    var x: int64 := peek64(e + i * 8);
    var s: int64 := skalar(op, x);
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

// Zeilen "<name> <x> <y> <soll> <schranke>" aus ulp.kat.
fn gitter(op: int64, c0: int64, c1: int64, c2: int64, e: int64, a: int64, soll: int64, grenze: int64): void {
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
    if ((peek8(puf + p) & 255) == c0 && (peek8(puf + p + 1) & 255) == c1 && (peek8(puf + p + 2) & 255) == c2 && (peek8(puf + p + 3) & 255) == 32) {
      poke64(e + n * 8, hex(puf + p + 4));
      poke64(soll + n * 8, hex(puf + p + 38));
      var g: int64 := 0;
      var r: int64 := p + 55;
      while (r < q) { var c: int64 := peek8(puf + r) & 255; if (c <= 57) { g := g * 16 + c - 48; } else { g := g * 16 + c - 87; } r := r + 1; }
      poke64(grenze + n * 8, g);
      n := n + 1;
    }
    p := q + 1;
  }
  if (n < 200) { melde("Gitter zu klein"c, op, n, 0, 0); return; }
  gleich("gitter"c, op, e, a, n);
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
    if (!gut) { melde("ulp"c, op, peek64(e + i * 8), y, s); }
    i := i + 1;
  }
  gleich("gitter+1"c, op, e + 8, a, n - 1);   // jede Zahl in der anderen Bahn
  Print("GITTER "c); PrintInt(op); Print(" "c); PrintIntLn(n);
}

fn main(): int64 {
  zelle := alloc(8);
  var e: int64 := alloc(MAXN * 8 + 64);
  var a: int64 := alloc(MAXN * 8 + 64);
  var soll: int64 := alloc(MAXN * 8);
  var grenze: int64 := alloc(MAXN * 8);
  gitter(0, 's' as int64, 'i' as int64, 'n' as int64, e, a, soll, grenze);
  gitter(1, 'c' as int64, 'o' as int64, 's' as int64, e, a, soll, grenze);
  gitter(2, 'e' as int64, 'x' as int64, 'p' as int64, e, a, soll, grenze);
  gitter(3, 'l' as int64, 'o' as int64, 'g' as int64, e, a, soll, grenze);

  // Sonderwerte: jede in Bahn 0, Bahn 1 und im Nachlauf.
  var so: int64 := alloc(256);
  var k: int64 := 0;
  poke64(so + k, 0x7FF8000000000123); k := k + 8;
  poke64(so + k, 0xFFF8000000000000); k := k + 8;
  poke64(so + k, 0x7FF0000000000000); k := k + 8;
  poke64(so + k, 0xFFF0000000000000); k := k + 8;
  poke64(so + k, 0); k := k + 8;
  poke64(so + k, 0x8000000000000000); k := k + 8;
  poke64(so + k, 1); k := k + 8;
  poke64(so + k, ein(1.0e-150)); k := k + 8;
  poke64(so + k, ein(1.0e-151)); k := k + 8;
  poke64(so + k, ein(8388608.0)); k := k + 8;
  poke64(so + k, ein(-8388607.999999)); k := k + 8;
  poke64(so + k, ein(1.0e300)); k := k + 8;
  poke64(so + k, ein(708.0)); k := k + 8;
  poke64(so + k, ein(-708.0)); k := k + 8;
  poke64(so + k, ein(709.782712893384)); k := k + 8;
  poke64(so + k, ein(709.79)); k := k + 8;
  poke64(so + k, ein(-740.0)); k := k + 8;
  poke64(so + k, ein(-746.0)); k := k + 8;
  poke64(so + k, ein(2.220446049250313e-16)); k := k + 8;
  poke64(so + k, ein(-1.0e-17)); k := k + 8;
  // log: Normalgrenze, Subnormale, Sprung bei sqrt(2)/2, Randwerte
  poke64(so + k, ein(1.0)); k := k + 8;
  poke64(so + k, ein(2.2250738585072014e-308)); k := k + 8;
  poke64(so + k, ein(2.225073858507201e-308)); k := k + 8;
  poke64(so + k, ein(1.7976931348623157e308)); k := k + 8;
  poke64(so + k, ein(0.7071067811865476)); k := k + 8;
  poke64(so + k, ein(0.7071067811865475)); k := k + 8;
  poke64(so + k, ein(1.4142135623730951)); k := k + 8;
  var op: int64 := 0;
  while (op < 4) {
    var w: int64 := 0;
    while (w < k) {
      var pos: int64 := 0;
      while (pos < 3) {
        poke64(e, ein(0.5)); poke64(e + 8, ein(-2.0)); poke64(e + 16, ein(3.0));
        poke64(e + pos * 8, peek64(so + w));
        gleich("sonder"c, op, e, a, 3);
        pos := pos + 1;
      }
      w := w + 8;
    }
    // Feldlaengen, die kein Vielfaches der Bahnzahl sind.
    var i: int64 := 0;
    while (i < 16) { poke64(e + i * 8, ein((i as f64) * 0.7 - 4.0)); i := i + 1; }
    var n: int64 := 0;
    while (n <= 9) { gleich("laenge"c, op, e, a, n); n := n + 1; }
    op := op + 1;
  }

  // Streuwerte und Werte dicht an den Vierteln (Zweige |r| < 0.3 / > 0.78125).
  var runde: int64 := 0;
  var z: int64 := 88172645463325252;
  while (runde < 60) {
    op := 0;
    while (op < 4) {
      var i: int64 := 0;
      while (i < 1024) {
        z := z * 6364136223846793005 + 1442695040888963407;
        var u: int64 := (z >> 33) & 1073741823;
        var f: f64 := (u as f64) / 1073741824.0 - 0.5;
        var x: f64 := f * 40.0;
        if ((runde & 3) == 1) { x := f * 16000000.0; }
        if ((runde & 3) == 2) { x := ((u & 1023) as f64) * 0.7853981633974483 + f * 0.001; }
        if (op == 2) { x := f * 1415.0; }
        if (op == 3) { x := MxExp(f * 1400.0); if ((runde & 3) == 1) { x := 1.0 + f * 0.01; } }
        poke64(e + i * 8, ein(x));
        i := i + 1;
      }
      gleich("streu"c, op, e, a, 1024);
      op := op + 1;
    }
    runde := runde + 1;
  }

  // Ueberlappung: Referenz ist die elementweise Vorwaertsschleife.
  var ref: int64 := alloc(512);
  var vers: int64 := alloc(32);
  poke64(vers, 0); poke64(vers + 8, 8); poke64(vers + 16, 0 - 8); poke64(vers + 24, 12);
  op := 0;
  while (op < 4) {
    var v: int64 := 0;
    while (v < 4) {
      var d: int64 := peek64(vers + v * 8);
      var i: int64 := 0;
      while (i < 32) {
        var b: int64 := ein((i as f64) * 0.3 + 0.1);
        poke64(e + i * 8, b); poke64(ref + i * 8, b);
        i := i + 1;
      }
      i := 0;
      while (i < 17) { poke64(ref + 64 + d + i * 8, skalar(op, peek64(ref + 64 + i * 8))); i := i + 1; }
      block(op, e + 64, e + 64 + d, 17);
      i := 0;
      while (i < 32 * 8) {
        if (peek8(e + i) != peek8(ref + i)) { melde("ueberlappung"c, op, d, i, 0); i := 32 * 8; }
        i := i + 1;
      }
      v := v + 1;
    }
    op := op + 1;
  }
  Print("HASH "c); PrintIntLn(hsum);

  // Rechnet der gepackte Kern? (nur x86-64: 8 von 8; sonst 0)
  var ix: int64 := 0;
  while (ix < 8) { poke64(e + ix * 8, ein((ix as f64) + 0.25)); ix := ix + 1; }
  Print("KERN "c); PrintInt(v_trig_kern_f64(e, a, 8, 0)); Print(" "c); PrintInt(v_exp_kern_f64(e, a, 8)); Print(" "c); PrintIntLn(v_log_kern_f64(e, a, 8));
  // Die Kerne von tanh/atan2/pow (Stufe 3) liegen nur im Abbild, wenn ein Aufrufer sie erreicht;
  // gemessen werden sie in tests/vlibm_2901_stufe3_test.sh.
  v_tanh_f64(e, a, 8); v_atan2_f64(e, e, a, 8); v_pow_f64(e, e, a, 8);
  if (fehler == 0) { PrintLn("ALL PASS"c); }
  Print("FEHLER "c); PrintIntLn(fehler);
  return 0;
}
LYX

lauf() { # ziel emulator kern-erwartet
  if ! "$LYXC" --std-path=. --target=$1 "$T/v.lyx" -o "$T/v_$1" > "$T/c.$1" 2>&1; then
    nok "$1: uebersetzt nicht" "$(grep -m3 -i error "$T/c.$1" | tr '\n' ' ')"; return; fi
  timeout 900 $2 "$T/v_$1" > "$T/$1.txt" 2>&1; rm -f qemu_*.core
  if grep -q '^ALL PASS' "$T/$1.txt" && grep -qx "KERN $3 $3 $3" "$T/$1.txt"; then ok "$1: bitgleich zur skalaren, ULP-Schranke, Kern $3/8"
  else nok "$1" "$(grep -m4 -E 'FAIL|KERN' "$T/$1.txt" | tr '\n' ' ')"; fi
}
lauf x86_64 "" 8
for Z in arm64 riscv; do
  EMU="$QEMU_ARM64"; [ "$Z" = riscv ] && EMU="$QEMU_RISCV64"
  if [ -z "$EMU" ] || ! command -v ${EMU%% *} > /dev/null 2>&1; then echo "SKIP $Z: kein Emulator"; continue; fi
  lauf $Z "$EMU" 0
  if [ -f "$T/$Z.txt" ] && cmp -s <(grep -E '^(HASH|GITTER)' "$T/x86_64.txt") <(grep -E '^(HASH|GITTER)' "$T/$Z.txt"); then ok "$Z: Ergebnisse gleich x86-64"; else nok "$Z: Pruefsumme weicht von x86-64 ab"; fi
done

# win64: derselbe Kern unter wine (PE, andere ABI drumherum).
if command -v wine > /dev/null 2>&1; then
  if "$LYXC" --std-path=. --target=win64 "$T/v.lyx" -o "$T/v.exe" > "$T/c.win" 2>&1; then
    WINEDEBUG=-all timeout 300 wine "$T/v.exe" 2>/dev/null | tr -d '\r' > "$T/win.txt"
    if grep -q '^ALL PASS' "$T/win.txt" && cmp -s <(grep -E '^(HASH|GITTER|KERN)' "$T/x86_64.txt") <(grep -E '^(HASH|GITTER|KERN)' "$T/win.txt"); then ok "win64: wie x86-64"; else nok "win64" "$(grep -m3 FAIL "$T/win.txt" | tr '\n' ' ')"; fi
  else nok "win64: uebersetzt nicht" "$(grep -m3 -i error "$T/c.win" | tr '\n' ' ')"; fi
else echo "SKIP win64: kein wine"; fi

# wasm32: kein Kern, keine Dateien im Modul -- kleine Probe (n=7) gegen x86-64.
if command -v node > /dev/null 2>&1; then
cat > "$T/w.lyx" <<'LYX'
import std.io;
import std.alloc;
import std.mathx;
import std.vlibm;
fn main(): int64 {
  var e: int64 := alloc(64); var a: int64 := alloc(64); var op: int64 := 0; var bad: int64 := 0;
  while (op < 4) {
    var i: int64 := 0;
    while (i < 7) { pokef64(e + i * 8, (i as f64) * 1.3 + 0.5); i := i + 1; }
    if (op == 0) { v_sin_f64(e, a, 7); }
    if (op == 1) { v_cos_f64(e, a, 7); }
    if (op == 2) { v_exp_f64(e, a, 7); }
    if (op == 3) { v_log_f64(e, a, 7); }
    i := 0;
    while (i < 7) { PrintInt(peek64(a + i * 8)); PrintLn(""c); i := i + 1; }
    op := op + 1;
  }
  return 0;
}
LYX
  awk '/^cat > "\$TMP\/wirt.mjs"/{f=1;next} f&&/^EOF$/{exit} f' tests/wasm32_2121_test.sh > "$T/wirt.mjs"
  if "$LYXC" --std-path=. "$T/w.lyx" -o "$T/w_x" > "$T/c.w" 2>&1 && "$LYXC" --std-path=. --target=wasm32 "$T/w.lyx" -o "$T/w.wasm" >> "$T/c.w" 2>&1; then
    "$T/w_x" > "$T/w.ref"
    (ulimit -v unlimited 2>/dev/null; node "$T/wirt.mjs" "$T/w.wasm" main) > "$T/w.wasm.txt" 2>&1
    if [ "$(wc -l < "$T/w.ref")" = 28 ] && cmp -s "$T/w.ref" "$T/w.wasm.txt"; then ok "wasm32: wie x86-64"; else nok "wasm32: Abweichung" "$(head -2 "$T/w.wasm.txt" | tr '\n' ' ')"; fi
  else nok "wasm32: uebersetzt nicht" "$(grep -m3 -i error "$T/c.w" | tr '\n' ' ')"; fi
else echo "SKIP wasm32: kein node"; fi

# lyxos: die Kernbytes stehen im Abbild (dieselben wie x86-64).
if "$LYXC" --std-path=. --target=lyxos "$T/v.lyx" -o "$T/v_lyxos" > "$T/c.lyxos" 2>&1; then
  # Das lyxos-Abbild traegt am Anfang jeder 4096-Byte-Seite einen 64-Byte-Kopf ("LYX!"); ein Kern,
  # der eine Seitengrenze quert, ist in der Datei zerschnitten. Vor dem Suchen die Koepfe abziehen.
  python3 -I -c 'import sys; d=open(sys.argv[1],"rb").read(); sys.stdout.write(b"".join(d[k+64:k+4096] for k in range(0,len(d),4096)).hex())' "$T/v_lyxos" > "$T/ly.hex"
  xxd -p "$T/v_x86_64" | tr -d '\n' > "$T/x.hex"
  fehlt=0
  for b in $(sed -n 's/.*return "\([0-9a-f]*\)"c; }$/\1/p' src/backend/vlibm_kern.lyx); do
    grep -q "$b" "$T/ly.hex" && grep -q "$b" "$T/x.hex" || fehlt=1
  done
  [ $fehlt = 0 ] && ok "lyxos und x86-64: beide Kerne im Abbild" || nok "Kernbytes fehlen im Abbild"
else
  nok "lyxos: uebersetzt nicht" "$(grep -m3 -i error "$T/c.lyxos" | tr '\n' ' ')"
fi

# Die eingecheckten Bytes stammen aus den .s-Dateien.
if command -v as > /dev/null 2>&1; then
  bash tools/gen_vlibm_kern.sh "$T/kern.lyx" && cmp -s "$T/kern.lyx" src/backend/vlibm_kern.lyx \
    && ok "vlibm_kern.lyx passt zu den .s-Dateien" || nok "vlibm_kern.lyx veraltet: bash tools/gen_vlibm_kern.sh"
else
  echo "SKIP: kein as"
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
