#!/bin/bash
# tests/vlibm_2901_erkennung_test.sh -- #2901 Stufe 2: eine Schleife
#   while (i < n) { pokef64(c + i*8, MxSin(peekf64(a + i*8))); i := i + 1; }
# (ebenso MxCos, MxExp, MxLog) wird auf den gepackten Kern aus src/backend/vlibm_*.s gelegt (cg_vfErkennen).
# Gemessen wird die WIRKUNG: (1) die Schleife liefert bitgleich dieselben Zahlen wie
# eine Schleife, die der Erkenner nicht trifft (Gitter, Sonderwerte in jeder Bahn,
# n = 0..9 und lang, Ziel == Quelle, Ziel = Quelle+8 und Quelle-8); (2) beidseitig
# am Erzeugnis: die erkannte Schleife traegt die Kernbytes, die unerkannte und
# eine Schleife ueber MxSinh NICHT; (3) arm64/riscv64 (skalar, gemeinsamer IR-Weg)
# liefern dieselbe Pruefsumme wie x86-64.
set -u
cd "$(dirname "$0")/.."
. "$(dirname "$0")/lib/qemu.sh"
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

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

// Erkannte Formen: eine je Funktion.
fn lSin(a: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { pokef64(c + i * 8, MxSin(peekf64(a + i * 8))); i := i + 1; }
}
fn lCos(a: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { pokef64(c + i * 8, MxCos(peekf64(a + i * 8))); i := i + 1; }
}
fn lExp(a: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { pokef64(c + i * 8, MxExp(peekf64(a + i * 8))); i := i + 1; }
}
fn lLog(a: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { pokef64(c + i * 8, MxLog(peekf64(a + i * 8))); i := i + 1; }
}
// Nicht erkannt: die int64-Deklaration vorweg ist keine Lesung (#3866 erkennt Hilfsvariablen). Gleiche Rechnung.
fn rSin(a: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { var nix: int64 := 0; var x: f64 := peekf64(a + i * 8); pokef64(c + i * 8, MxSin(x)); i := i + 1; }
}
fn rCos(a: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { var nix: int64 := 0; var x: f64 := peekf64(a + i * 8); pokef64(c + i * 8, MxCos(x)); i := i + 1; }
}
fn rExp(a: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { var nix: int64 := 0; var x: f64 := peekf64(a + i * 8); pokef64(c + i * 8, MxExp(x)); i := i + 1; }
}
fn rLog(a: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { var nix: int64 := 0; var x: f64 := peekf64(a + i * 8); pokef64(c + i * 8, MxLog(x)); i := i + 1; }
}
// MxSinh: kein gepackter Kern, bleibt skalar.
fn lSinh(a: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { pokef64(c + i * 8, MxSinh(peekf64(a + i * 8))); i := i + 1; }
}

fn los(op: int64, ref: int64, a: int64, c: int64, n: int64): void {
  if (ref == 0) {
    if (op == 0) { lSin(a, c, n); } else if (op == 1) { lCos(a, c, n); } else if (op == 2) { lExp(a, c, n); } else { lLog(a, c, n); }
  } else {
    if (op == 0) { rSin(a, c, n); } else if (op == 1) { rCos(a, c, n); } else if (op == 2) { rExp(a, c, n); } else { rLog(a, c, n); }
  }
}

var fehler: int64 := 0;
fn fuell(p: int64, n: int64, op: int64, sp: int64): void {
  var i: int64 := 0;
  var s: int64 := 88172645463325252 + op * 7919 + sp;
  while (i < n) {
    s := s * 6364136223846793005 + 1442695040888963407;
    var m: int64 := (s >> 11) & 0xFFFFFFFFFFFFF;
    var u: f64 := ((m as f64) / 4503599627370496.0) * 40.0 - 20.0;
    if (op == 2) { u := u * 30.0; }
    if (op == 3) { u := (u * u + 0.001) * 1000.0 + u; if (u < 0.0) { u := 0.0 - u; } }
    pokef64(p + i * 8, u);
    i := i + 1;
  }
  // Sonderwerte an wechselnden Stellen (jede Bahn, Nachlauf)
  if (sp > 0 && n > 0) {
    var k: int64 := sp % n;
    if (sp % 5 == 0) { pokef64(p + k * 8, 0.0); poke64(p + ((k + 3) % n) * 8, 0x8000000000000000); }
    if (sp % 5 == 1) { poke64(p + k * 8, 0x7FF8000000000000); }
    if (sp % 5 == 2) { poke64(p + k * 8, 0x7FF0000000000000); }
    if (sp % 5 == 3) { pokef64(p + k * 8, 1.0e300); }
    if (sp % 5 == 4) { pokef64(p + k * 8, 0.0 - 1.0e-200); }
  }
}

fn vergleich(op: int64, n: int64, sp: int64, art: int64): void {
  var ein: int64 := alloc(8 * (n + 8));
  var u: int64 := alloc(8 * (n + 8));
  var v: int64 := alloc(8 * (n + 8));
  fuell(ein, n, op, sp);
  var i: int64 := 0;
  var a: int64 := ein;
  var cu: int64 := u;
  var cv: int64 := v;
  if (art == 1) { memcpy(u, ein, n * 8); memcpy(v, ein, n * 8); a := u; cu := u; a := u; }
  // art 0 getrennt, 1 Ziel == Quelle, 2 Ziel = Quelle + 8, 3 Ziel = Quelle - 8
  if (art == 1) { a := u; cu := u; }
  los(op, 0, a, cu, n);
  var a2: int64 := ein;
  var cv2: int64 := v;
  if (art == 1) { a2 := v; cv2 := v; }
  if (art == 2) {
    memcpy(u, ein, n * 8); memcpy(v, ein, n * 8);
    los(op, 0, u, u + 8, n - 1); los(op, 1, v, v + 8, n - 1);
    cu := u; cv2 := v;
  }
  if (art == 3) {
    memcpy(u + 8, ein, n * 8); memcpy(v + 8, ein, n * 8);
    los(op, 0, u + 8, u, n); los(op, 1, v + 8, v, n);
    cu := u; cv2 := v;
  }
  if (art < 2) { los(op, 1, a2, cv2, n); }
  i := 0;
  var m: int64 := n;
  if (art == 2) { m := n; }
  while (i < m) {
    var x: int64 := peek64(cu + i * 8);
    var y: int64 := peek64(cv2 + i * 8);
    if (x != y && ((x & 0x7FFFFFFFFFFFFFFF) <= 0x7FF0000000000000 || (y & 0x7FFFFFFFFFFFFFFF) <= 0x7FF0000000000000)) {
      if (fehler < 8) { Print("FAIL op="c); PrintInt(op); Print(" n="c); PrintInt(n); Print(" art="c); PrintInt(art); Print(" i="c); PrintInt(i); Print(" ist="c); PrintInt(x); Print(" soll="c); PrintIntLn(y); }
      fehler := fehler + 1;
    }
    merke(x);
    i := i + 1;
  }
}

fn main(): int64 {
  var op: int64 := 0;
  while (op < 4) {
    var art: int64 := 0;
    while (art < 4) {
      var n: int64 := 0;
      while (n < 12) {
        var sp: int64 := 0;
        while (sp < 12) { vergleich(op, n, sp, art); sp := sp + 1; }
        n := n + 1;
      }
      vergleich(op, 1000, 0, art); vergleich(op, 1001, 7, art); vergleich(op, 999, 503, art);
      art := art + 1;
    }
    op := op + 1;
  }
  var d: int64 := alloc(160);
  lSinh(d, d, 0);
  Print("FEHLER "c); PrintIntLn(fehler);
  Print("HASH "c); PrintIntLn(hsum);
  return 0;
}
LYX
echo "" > /dev/null
if "$LYXC" --std-path=. "$T/e.lyx" -o "$T/e_x" > "$T/c.x" 2>&1; then
  (ulimit -v 8000000; timeout 300 "$T/e_x" > "$T/x.txt" 2>&1)
  if grep -q '^FEHLER 0$' "$T/x.txt"; then ok "x86: erkannte Schleife bitgleich zur unerkannten (sin, cos, exp, log; n 0..11/1000; Ziel==Quelle, +8, -8; Sonderwerte)"; else nok "x86 Vergleich" "$(head -5 "$T/x.txt")"; fi
else nok "x86 Uebersetzung" "$(head -5 "$T/c.x")"; fi

# Wiederaufnahme nach einem Sonderfall: ein 0.0 vorn darf den Kern nicht fuer den Rest der Schleife
# abschalten (ohne Wiederaufnahme lief alles dahinter skalar: 97 statt 13 ns je Element). Gemessen
# wird die Zeit, nicht die Zahl: Verhaeltnis "Schleife mit Nullen" zu "ohne" je Median aus 5 Laeufen
# ueber 200000 Elemente; Wiederaufnahme ~1, ohne Wiederaufnahme ~8. Schwelle 3.
cat > "$T/z.lyx" <<'LYX'
import std.io;
import std.alloc;
import std.mathx;
import std.time;
fn lSin(a: int64, c: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) { pokef64(c + i * 8, MxSin(peekf64(a + i * 8))); i := i + 1; }
}
fn zeit(a: int64, c: int64, n: int64): int64 {
  var best: int64 := 0;
  var k: int64 := 0;
  while (k < 5) {
    var t0: int64 := NowUs();
    var r: int64 := 0;
    while (r < 10) { lSin(a, c, n); r := r + 1; }
    var t: int64 := NowUs() - t0;
    if (k == 0 || t < best) { best := t; }
    k := k + 1;
  }
  return best;
}
fn main(): int64 {
  var n: int64 := 200000;
  var a: int64 := alloc(8 * n); var c: int64 := alloc(8 * n);
  var i: int64 := 0;
  while (i < n) { pokef64(a + i * 8, (i as f64) * 0.001 + 0.5); i := i + 1; }
  var ohne: int64 := zeit(a, c, n);
  pokef64(a, 0.0); pokef64(a + 8000, 0.0); pokef64(a + 80000, 0.0);
  var mit: int64 := zeit(a, c, n);
  PrintInt(ohne); Print(" "c); PrintInt(mit); Print(" "c); PrintIntLn(mit * 10 / ohne);
  return 0;
}
LYX
if "$LYXC" --std-path=. "$T/z.lyx" -o "$T/z_x" > "$T/c.z" 2>&1; then
  r=$( (ulimit -v 8000000; taskset -c 2 "$T/z_x" 2>/dev/null || "$T/z_x") | tail -1)
  q=${r##* }
  if [ -n "$q" ] && [ "$q" -lt 30 ]; then ok "Wiederaufnahme nach 0.0: Zeitverhaeltnis mit/ohne Nullen ${q}/10 (< 3)"; else nok "Wiederaufnahme" "Zeiten ohne/mit/Verhaeltnis*10: $r"; fi
else nok "Wiederaufnahme: Uebersetzung" "$(head -3 "$T/c.z")"; fi

# Erzeugnis: Kernbytes (die ersten 24 Byte des Trig-Kerns) kommen vor -- einmal fuer sin/cos, einmal fuer exp.
ktrig=$(sed -n 's/.*vlibmTrigBytes(): pchar { return "\([0-9a-f]\{48\}\).*/\1/p' src/backend/vlibm_kern.lyx)
kexp=$(sed -n 's/.*vlibmExpBytes(): pchar { return "\([0-9a-f]\{48\}\).*/\1/p' src/backend/vlibm_kern.lyx)
klog=$(sed -n 's/.*vlibmLogBytes(): pchar { return "\([0-9a-f]\{48\}\).*/\1/p' src/backend/vlibm_kern.lyx)
hexe=$(xxd -p "$T/e_x" 2>/dev/null | tr -d '\n')
nt=$(grep -o "$ktrig" <<<"$hexe" | wc -l); nl=$(grep -o "$klog" <<<"$hexe" | wc -l); ne=$(grep -o "$kexp" <<<"$hexe" | wc -l)
# lSin, lCos tragen je eine Kopie des Trig-Kerns, lExp eine des Exp-Kerns; die r*-Schleifen keine.
if [ -n "$ktrig" ] && [ "$nt" = 2 ] && [ "$ne" = 1 ] && [ "$nl" = 1 ]; then ok "Erzeugnis: Trig-Kern 2x (lSin, lCos), Exp-Kern 1x (lExp), Log-Kern 1x (lLog); rSin/rCos/rExp/rLog/lSinh ohne"; else nok "Erzeugnis" "trig=$nt exp=$ne log=$nl (soll 2/1/1)"; fi

# arm64 / riscv64: dieselbe Pruefsumme (skalar, gemeinsamer IR-Weg).
hx=$(grep '^HASH' "$T/x.txt")
for z in arm64:"$QEMU_ARM64" riscv64:"$QEMU_RISCV64"; do
  t=${z%%:*}; q=${z#*:}
  if [ -z "$q" ]; then echo "HINWEIS $t: kein qemu"; continue; fi
  if "$LYXC" --std-path=. --target=$t "$T/e.lyx" -o "$T/e_$t" > "$T/c.$t" 2>&1; then
    h=$(timeout 900 "$q" "$T/e_$t" 2>&1 | grep -E '^(HASH|FEHLER)' | tr '\n' ' '); rm -f qemu_*.core
    if [ "$h" = "FEHLER 0 $hx " ]; then ok "$t: gleiche Pruefsumme wie x86-64"; else nok "$t" "$h gegen $hx"; fi
  else nok "$t Uebersetzung" "$(head -3 "$T/c.$t")"; fi
done
echo "$PASS PASS, $FAIL FAIL"; [ "$FAIL" = 0 ]
