#!/usr/bin/env bash
# tests/vlibm_3866_formen_test.sh -- #3866: die Gleitkomma-Erkennung (cg_vfErkennen)
# greift auch bei for..to, for..in, for(;;), Array-Index und Hilfsvariable im Rumpf,
# bei atan2/pow (zwei Eingabefelder) und bei pow mit ganzzahligem y (x auch 1, 2).
# Gemessen wird die WIRKUNG: (1) jede erkannte Form liefert bitgleich dieselben
# Zahlen wie dieselbe Rechnung in unerkannter Form (eine int64-Deklaration vorweg
# sperrt die Erkennung), mit Sonderwerten in jeder Bahn, Ueberlappung und n=0..9;
# (2) am Erzeugnis: die Kerne stehen je erkannter Schleife einmal da, in den
# Referenzen keiner; (3) der Kern rechnet ganzzahlige Potenzen selbst.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
LYXC="${LYXC:-./lyxc}"
# e.lyx hat ~800 Zeilen erzeugte Funktionen: unter Last mehr als die 60 s des Guards.
LYXC_TIMEOUT="${LYXC_TIMEOUT:-600}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="tests/lib/lyxc_guard.sh"; . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# ---------------------------------------------------------------- Quelle erzeugen
python3 -I - "$T/e.lyx" <<'PY'
import sys
# name -> (Signatur, erkannter Rumpf, Referenz-Rumpf)
def fn(name, body, sig="a: int64, b: int64, c: int64, n: int64"):
    return "fn %s(%s): void {\n  %s\n}\n" % (name, sig, body)
L = lambda p: "peekf64(%s + i * 8)" % p
S = lambda v: "pokef64(c + i * 8, %s);" % v
nix = "var nix: int64 := 0; "
forms = {
 "while": lambda pre,st: "var i: int64 := 0; while (i < n) { %s%s i := i + 1; }" % (pre, st),
 "forto": lambda pre,st: "for i := 0 to n - 1 do { %s%s }" % (pre, st),
 "range": lambda pre,st: "for i in 0..n { %s%s }" % (pre, st),
 "forc":  lambda pre,st: "for i := 0; i < n; i := i + 1 { %s%s }" % (pre, st),
 "tobis": lambda pre,st: "var m: int64 := n - 1; if (m < 0) { m := 0; } for i := 1 to m do { %s%s }" % (pre, st),
 "zum2":  lambda pre,st: "var m: int64 := n + 2; for i := 0 to m - 2 do { %s%s }" % (pre, st),
 "lit":   lambda pre,st: "for i := 2 to 8 do { %s%s }" % (pre, st),
 "punkt": lambda pre,st: "for i in 0..n - 1 { %s%s }" % (pre, st),
 "step2": lambda pre,st: "for i := 0 to n - 1 step 2 do { %s%s }" % (pre, st),
 "down":  lambda pre,st: "for i := n - 1 downto 0 do { %s%s }" % (pre, st),
 # #4029: while/for(;;) abwaerts, `<=`, Schrittweite
 "wle":   lambda pre,st: "var i: int64 := 0; while (i <= n - 1) { %s%s i := i + 1; }" % (pre, st),
 "wdown": lambda pre,st: "var i: int64 := n - 1; while (i >= 0) { %s%s i := i - 1; }" % (pre, st),
 "wgt":   lambda pre,st: "var i: int64 := n - 1; while (i > 2) { %s%s i := i - 2; }" % (pre, st),
 "cdown": lambda pre,st: "for i := n - 1; i >= 1; i := i - 1 { %s%s }" % (pre, st),
 "dstep": lambda pre,st: "for i := n - 1 downto 1 step 3 do { %s%s }" % (pre, st),
}
extra = ("tobis", "zum2", "lit", "punkt", "wle", "wgt", "cdown", "dstep")
ops = {
 "sin":   ("", S("MxSin(%s)" % L("a"))),
 "tanh":  ("", S("MxTanh(%s)" % L("a"))),
 "atan2": ("", S("MxAtan2(%s, %s)" % (L("a"), L("b")))),
 "pow":   ("", S("MxPow(%s, %s)" % (L("a"), L("b")))),
 "hilf":  ("var x: f64 := %s; var y: f64 := %s; " % (L("a"), L("b")), S("lmPow(x, y)")),
 "add":   ("", S("%s + %s" % (L("a"), L("b")))),
 "fma":   ("", S("%s * %s - %s" % (L("a"), L("b"), L("a")))),
 "hadd":  ("var x: f64 := %s; " % L("a"), S("x * x")),
}
out = "import std.io;\nimport std.alloc;\nimport std.mathx;\nimport std.libm;\n"
pairs = []
for f, mk in forms.items():
    for o, (pre, st) in ops.items():
        if f in extra and o not in ("pow", "add"): continue
        e = "e_%s_%s" % (f, o); r = "r_%s_%s" % (f, o)
        out += fn(e, mk(pre, st)) + fn(r, mk(nix + pre, st))
        pairs.append((e, r, o))
# Arrays
arrops = {
 "asin":   ("", "c[i] := MxSin(a[i]);"),
 "apow":   ("", "c[i] := MxPow(a[i], b[i]);"),
 "aatan":  ("", "c[i] := MxAtan2(a[i], b[i]);"),
 "amul":   ("", "c[i] := a[i] * b[i];"),
 "ahilf":  ("var x: f64 := a[i]; var y: f64 := b[i]; ", "c[i] := x * y + x;"),
}
arr = ""
f32ops = []
for o, (pre, st) in arrops.items():
    for tag, p in (("e", pre), ("r", nix + pre)):
        arr += "fn %s_%s(n: int64, a: [64]f64, b: [64]f64, c: [64]f64): void {\n  for i := 0 to n - 1 do { %s%s }\n}\n" % (tag, o, p, st)
for typ, tag2 in (("f64[]", "dyn"), ("[64]f32", "f32")):
    for o, st in (("sin", "c[i] := MxSin(a[i]);"), ("mul", "c[i] := a[i] * b[i];"), ("pow", "c[i] := MxPow(a[i], b[i]);")):
        for tag, p in (("e", ""), ("r", nix)):
            arr += "fn %s_%s%s(n: int64, a: %s, b: %s, c: %s): void {\n  for i := 0 to n - 1 do { %s%s }\n}\n" % (tag, tag2, o, typ, typ, typ, p, st)
        if tag2 == "dyn": arrops["dyn" + o] = None
        else: f32ops.append("f32" + o)
out += arr
out += """
var fehler: int64 := 0;
var hsum: int64 := 0;
fn gleich(x: int64, y: int64): bool {
  if (x == y) { return true; }
  return (x & 0x7FFFFFFFFFFFFFFF) > 0x7FF0000000000000 && (y & 0x7FFFFFFFFFFFFFFF) > 0x7FF0000000000000;
}
fn fuell(p: int64, n: int64, sp: int64, art: int64): void {
  var i: int64 := 0;
  var s: int64 := 88172645463325252 + sp * 7919 + art;
  while (i < n) {
    s := s * 6364136223846793005 + 1442695040888963407;
    var m: int64 := (s >> 11) & 0xFFFFFFFFFFFFF;
    var u: f64 := ((m as f64) / 4503599627370496.0) * 20.0 - 8.0;
    // art 1: ganzzahlig (pow-Exponenten und -Basen), art 2: klein ganzzahlig
    if (art == 1) { u := ((m >> 20) % 129 - 64) as f64; }
    if (art == 2) { u := ((m >> 20) % 7 - 1) as f64; }
    pokef64(p + i * 8, u);
    i := i + 1;
  }
  if (sp > 0 && n > 0) {
    var k: int64 := sp % n;
    if (sp % 6 == 0) { pokef64(p + k * 8, 0.0); poke64(p + ((k + 1) % n) * 8, 0x8000000000000000); }
    if (sp % 6 == 1) { poke64(p + k * 8, 0x7FF8000000000000); }
    if (sp % 6 == 2) { poke64(p + k * 8, 0x7FF0000000000000); }
    if (sp % 6 == 3) { pokef64(p + k * 8, 1.0e300); pokef64(p + ((k + 1) % n) * 8, 1.0); }
    if (sp % 6 == 4) { pokef64(p + k * 8, 2.0); pokef64(p + ((k + 1) % n) * 8, 2.0); }
  }
}
fn pruef(name: pchar, u: int64, v: int64, n: int64): void {
  var i: int64 := 0;
  while (i < n) {
    var x: int64 := peek64(u + i * 8);
    var y: int64 := peek64(v + i * 8);
    if (!gleich(x, y)) {
      if (fehler < 8) { Print("ABW "c); Print(name); Print(" i="c); PrintInt(i); Print(" n="c); PrintInt(n); Print(" ist="c); PrintInt(x); Print(" soll="c); PrintIntLn(y); }
      fehler := fehler + 1;
    }
    hsum := hsum * 1099511628211 + x;
    i := i + 1;
  }
}
"""
calls = ""
for k, (e, r, o) in enumerate(pairs):
    calls += """
  art := 0; while (art < 4) { n := 0; while (n < 10) { sp := 0; while (sp < 13) {
    lauf := 0; while (lauf < 3) {
      // lauf 0: getrennt; 1: Ziel = Quelle a + 8; 2: Ziel = Quelle b + 8
      var k: int64 := 0; while (k < 16) { poke64(u + k * 8, 0); poke64(v + k * 8, 0); k := k + 1; }
      fuell(a, n + 1, sp, art); fuell(b, n + 1, sp + 3, art / 2 * 2); if (art == 3) { fuell(b, n + 1, sp, 1); }
      memcpy(a2, a, 8 * (n + 1)); memcpy(b2, b, 8 * (n + 1));
      if (lauf == 0) { %(e)s(a, b, u, n); %(r)s(a, b, v, n); pruef("%(e)s"c, u, v, n); }
      if (lauf == 1) { %(e)s(a, b, a + 8, n); %(r)s(a2, b2, a2 + 8, n); pruef("%(e)s+a"c, a, a2, n + 1); }
      if (lauf == 2) { %(e)s(a, b, b + 8, n); %(r)s(a2, b2, b2 + 8, n); pruef("%(e)s+b"c, b, b2, n + 1); }
      lauf := lauf + 1;
    }
    sp := sp + 1; } n := n + 1; } art := art + 1; }
""" % {"e": e, "r": r}
acalls = ""
for o in arrops:
    acalls += """
  n := 0; while (n <= 64) {
    sp := n * 7 + 1; art := n %% 4;
    var j: int64 := 0; while (j < 64) { x[j] := 0.0; y[j] := 0.0; z[j] := 0.0; w[j] := 0.0; j := j + 1; }
        fuell(p, 64, sp, art / 2 * 2); fuell(q, 64, sp + 3, art);
    j := 0; while (j < 64) { x[j] := peekf64(p + j * 8); y[j] := peekf64(q + j * 8); j := j + 1; }
    e_%(o)s(n, x, y, z); r_%(o)s(n, x, y, w);
    j := 0; while (j < 64) { pokef64(p + j * 8, z[j]); pokef64(q + j * 8, w[j]); j := j + 1; }
    pruef("%(o)s"c, p, q, 64);
    n := n + 1; }
""" % {"o": o}
for o in f32ops:
    acalls += """
  n := 0; while (n <= 64) {
    sp := n * 5 + 2; art := n %% 4;
    fuell(p, 64, sp, art / 2 * 2); fuell(q, 64, sp + 3, art);
    var j: int64 := 0; while (j < 64) { x[j] := peekf64(p + j * 8) as f32; y[j] := peekf64(q + j * 8) as f32; z[j] := 0.0; w[j] := 0.0; j := j + 1; }
    e_%(o)s(n, x, y, z); r_%(o)s(n, x, y, w);
    j := 0; while (j < 64) { pokef64(p + j * 8, z[j] as f64); pokef64(q + j * 8, w[j] as f64); j := j + 1; }
    pruef("%(o)s"c, p, q, 64);
    // Ziel == Quelle a
    j := 0; while (j < 64) { z[j] := x[j]; w[j] := x[j]; j := j + 1; }
    e_%(o)s(n, z, y, z); r_%(o)s(n, w, y, w);
    j := 0; while (j < 64) { pokef64(p + j * 8, z[j] as f64); pokef64(q + j * 8, w[j] as f64); j := j + 1; }
    pruef("%(o)s c=a"c, p, q, 64);
    n := n + 1; }
""" % {"o": o}
# aufteilen: eine Funktion je Block (Rahmen klein)
main = ""
blocks = [calls_i for calls_i in calls.split("\n  art := 0;") if calls_i.strip()]
for i, bl in enumerate(blocks):
    out += "fn lauf%d(): void { var art: int64 := 0; var n: int64 := 0; var sp: int64 := 0; var lauf: int64 := 0; var a: int64 := alloc(128); var b: int64 := alloc(128); var u: int64 := alloc(128); var v: int64 := alloc(128); var a2: int64 := alloc(128); var b2: int64 := alloc(128);\n  art := 0;%s}\n" % (i, bl)
    main += "  lauf%d();\n" % i
for i, bl in enumerate([x for x in acalls.split("\n  n := 0;") if x.strip()]):
    t = "[64]f32" if "e_f32" in bl else "[64]f64"
    out += "fn alauf%d(): void { var n: int64 := 0; var sp: int64 := 0; var art: int64 := 0; var x: @T; var y: @T; var z: @T; var w: @T; var p: int64 := alloc(512); var q: int64 := alloc(512);\n  n := 0;%s}\n".replace("@T", t) % (i, bl)
    main += "  alauf%d();\n" % i
out += "fn main(): int64 {\n" + main + "  Print(\"FEHLER \"c); PrintIntLn(fehler);\n  Print(\"HASH \"c); PrintIntLn(hsum);\n  return 0;\n}\n"
open(sys.argv[1], "w").write(out)
PY

if "$LYXC" --std-path=. "$T/e.lyx" -o "$T/e" > "$T/c.log" 2>&1; then
  (ulimit -v 8000000; timeout 300 "$T/e" > "$T/x.txt" 2>&1); rc=$?
  if [ $rc = 0 ] && grep -q '^FEHLER 0$' "$T/x.txt"; then ok "erkannte Formen bitgleich zur unerkannten (while/for-to/range/for(;;)/Array/Hilfsvariable, Sonderwerte, Ueberlappung)"
  else no "Vergleich rc=$rc" "$(head -8 "$T/x.txt")"; fi
else no "uebersetzt nicht" "$(grep -v '^ ' "$T/c.log" | tail -5)"; fi

# -------------------------------------------- Erzeugnis: Kerne je erkannter Schleife
kern() { sed -n "s/.*vlibm$1Bytes(): pchar { return \"\([0-9a-f]\{48\}\).*/\1/p" src/backend/vlibm_kern.lyx; }
hexe=$(xxd -p "$T/e" 2>/dev/null | tr -d '\n')
zk() { grep -o "$(kern $1)" <<<"$hexe" | wc -l; }
# sin: 4 Formen + [64], f64[], [64]f32; tanh: 4; atan2: 4 + Array; pow: 4 + 4 (Hilfsvariable) + Array,
# tobis/zum2/lit/a..b (je 1), f64[], [64]f32. #4029: step, downto und while abwaerts tragen ihn auch.
r="$(zk Trig) $(zk Tanh) $(zk Atan2) $(zk Pow)"
# 7 Formen mit allen Ops (while/forto/range/forc/step2/down/wdown) + 8 nur pow (+ 3 Array-Formen): jede Form erkannt.
soll="10 7 8 25"
[ "$r" = "$soll" ] && ok "Kernbytes: trig/tanh/atan2/pow = $r, Referenzen ohne" || no "Kernbytes" "trig/tanh/atan2/pow = $r (soll $soll)"
# Gepacktes SSE der elementweisen Formen (add, fma, hadd, amul, ahilf): ADDPD/MULPD/SUBPD
if "$LYXC" --std-path=. --emit=obj "$T/e.lyx" -o "$T/e.o" > /dev/null 2>&1; then
  objdump -d --no-show-raw-insn "$T/e.o" > "$T/e.s"
  hat() { awk -v f="<$1>:" 'index($0,f){p=1;next} /^$/{p=0} p' "$T/e.s" | grep -cE '\b(addpd|mulpd|subpd)\b'; }
  miss=""
  [ "$(awk -v f="<e_f32mul>:" 'index($0,f){p=1;next} /^$/{p=0} p' "$T/e.s" | grep -cw mulps)" -gt 0 ] || miss="$miss e_f32mul(mulps)"
  for f in e_while_add e_forto_add e_range_fma e_forc_hadd e_amul e_ahilf; do [ "$(hat $f)" -gt 0 ] || miss="$miss $f"; done
  for f in r_while_add r_forto_add r_range_fma r_forc_hadd r_amul r_ahilf; do [ "$(hat $f)" = 0 ] || miss="$miss $f(!)"; done
  [ -z "$miss" ] && ok "gepackte Befehle in den erkannten Formen, keine in den Referenzen" || no "gepackt" "$miss"
else no "obj" "uebersetzt nicht"; fi

# -------------------------------------------- pow mit ganzzahligem y im Kern
cat > "$T/p.lyx" <<'LYX'
import std.io;
import std.alloc;
import std.libm;
fn main(): int64 {
  var x: int64 := alloc(16); var y: int64 := alloc(16); var z: int64 := alloc(16);
  var basen: [14]f64;
  basen[0] := 1.0; basen[1] := 2.0; basen[2] := 3.0; basen[3] := 0.5; basen[4] := 1.5; basen[5] := 7.0; basen[6] := 10.0;
  basen[7] := 0.1; basen[8] := 1.0e300; basen[9] := 3.0e-200; basen[10] := 65536.0; basen[11] := 1.0000000001; basen[12] := 123456789.0; basen[13] := 0.25;
  var abw: int64 := 0; var kern: int64 := 0; var paare: int64 := 0;
  var i: int64 := 0;
  while (i < 14) {
    var j: int64 := 0;
    while (j < 14) {
      var k: int64 := 0 - 64;
      while (k <= 64) {
        pokef64(x, basen[i]); pokef64(x + 8, basen[j]); pokef64(y, k as f64); pokef64(y + 8, (0 - k / 2) as f64);
        var r: int64 := v_pow_kern_f64(x, y, z, 2);
        if (r == 2) {
          kern := kern + 1;
          var s0: f64 := lmPow(basen[i], k as f64); var s1: f64 := lmPow(basen[j], (0 - k / 2) as f64);
          var t: int64 := alloc(16); pokef64(t, s0); pokef64(t + 8, s1);
          if (peek64(t) != peek64(z) || peek64(t + 8) != peek64(z + 8)) { abw := abw + 1; }
        }
        paare := paare + 1;
        k := k + 1;
      }
      j := j + 1;
    }
    i := i + 1;
  }
  Print("ABW "c); PrintIntLn(abw); Print("KERN "c); PrintIntLn(kern); Print("PAARE "c); PrintIntLn(paare);
  // x in {1, 2}: immer im Kern
  var immer: int64 := 0;
  var k: int64 := 0;
  k := 0 - 64;
  while (k <= 64) {
    pokef64(x, 1.0); pokef64(x + 8, 2.0); pokef64(y, k as f64); pokef64(y + 8, k as f64);
    if (v_pow_kern_f64(x, y, z, 2) == 2 && peekf64(z) == 1.0 && peekf64(z + 8) == lmLdexp(1.0, k)) { immer := immer + 1; }
    k := k + 1;
  }
  Print("EINSZWEI "c); PrintIntLn(immer);
  return 0;
}
LYX
if "$LYXC" --std-path=. "$T/p.lyx" -o "$T/p" > "$T/c.log" 2>&1; then
  (ulimit -v 8000000; timeout 60 "$T/p" > "$T/p.txt" 2>&1)
  abw=$(awk '/^ABW/{print $2}' "$T/p.txt"); kn=$(awk '/^KERN/{print $2}' "$T/p.txt"); eins=$(awk '/^EINSZWEI/{print $2}' "$T/p.txt")
  [ "$abw" = 0 ] && [ "${kn:-0}" -gt 3000 ] && ok "pow ganzzahlig: Kern bitgleich zu lmPow ($kn Paare im Kern)" || no "pow ganz" "$(cat "$T/p.txt")"
  [ "$eins" = 129 ] && ok "pow: x in {1,2} mit ganzzahligem y in [-64,64] rechnet der Kern (129/129)" || no "pow x=1,2" "$eins/129"
else no "pow-Probe uebersetzt nicht" "$(tail -3 "$T/c.log")"; fi

# Eine eigene Funktion gleichen Namens ist NICHT die aus std.mathx: kein Kern.
printf 'import std.io;\nimport std.alloc;\nfn MxSin(x: f64): f64 { return x + 1.0; }\nfn main(): int64 {\n  var a: int64 := alloc(80); var c: int64 := alloc(80); var i: int64 := 0;\n  while (i < 8) { pokef64(a + i * 8, 1.0); i := i + 1; }\n  i := 0;\n  while (i < 8) { pokef64(c + i * 8, MxSin(peekf64(a + i * 8))); i := i + 1; }\n  PrintIntLn((peekf64(c) * 1000.0) as int64);\n  return 0;\n}\n' > "$T/u.lyx"
"$LYXC" --std-path=. "$T/u.lyx" -o "$T/u" > /dev/null 2>&1
got=$("$T/u" 2>&1); [ "$got" = 2000 ] && ok "eigene MxSin wird gerufen (2000), nicht der Kern" || no "eigene MxSin" "$got statt 2000"

# -------------------------------------------- lyxos: AUSGEFUEHRT (lbf_run, nur Globale)
cat > "$T/g.lyx" <<'LYX'
var x0: int64 := 0;
var x1: int64 := 0;
var y0: int64 := 0;
var y1: int64 := 0;
var z0: int64 := 0;
var z1: int64 := 0;
fn main(): int64 {
  var x: int64 := @x0; var y: int64 := @y0; var z: int64 := @z0;
  if (@x1 != x + 8 || @y1 != y + 8 || @z1 != z + 8) { return 9; }
  var h: int64 := 0;
  pokef64(x, 0.5); pokef64(x + 8, 1.25); pokef64(y, 0.5); pokef64(y + 8, 1.5); if (v_trig_kern_f64(x, z, 2, 0) != 2) { return 10; } h := h * 31 + peek64(z) * 7 + peek64(z + 8);
  pokef64(x, 0.5); pokef64(x + 8, 1.25); pokef64(y, 0.5); pokef64(y + 8, 1.5); if (v_trig_kern_f64(x, z, 2, 1) != 2) { return 11; } h := h * 31 + peek64(z) * 7 + peek64(z + 8);
  pokef64(x, 0.5); pokef64(x + 8, 3.0); pokef64(y, 0.5); pokef64(y + 8, 1.5); if (v_exp_kern_f64(x, z, 2) != 2) { return 12; } h := h * 31 + peek64(z) * 7 + peek64(z + 8);
  pokef64(x, 0.5); pokef64(x + 8, 3.0); pokef64(y, 0.5); pokef64(y + 8, 1.5); if (v_log_kern_f64(x, z, 2) != 2) { return 13; } h := h * 31 + peek64(z) * 7 + peek64(z + 8);
  pokef64(x, 0.5); pokef64(x + 8, 3.0); pokef64(y, 0.5); pokef64(y + 8, 1.5); if (v_tanh_kern_f64(x, z, 2) != 2) { return 14; } h := h * 31 + peek64(z) * 7 + peek64(z + 8);
  pokef64(x, 0.5); pokef64(x + 8, 3.0); pokef64(y, 0.5); pokef64(y + 8, 1.5); if (v_atan2_kern_f64(x, y, z, 2) != 2) { return 15; } h := h * 31 + peek64(z) * 7 + peek64(z + 8);
  pokef64(x, 1.5); pokef64(x + 8, 2.5); pokef64(y, 0.5); pokef64(y + 8, 1.5); if (v_pow_kern_f64(x, y, z, 2) != 2) { return 16; } h := h * 31 + peek64(z) * 7 + peek64(z + 8);
  pokef64(x, 3.0); pokef64(x + 8, 2.0); pokef64(y, 2.0); pokef64(y + 8, 10.0); if (v_pow_kern_f64(x, y, z, 2) != 2) { return 17; } h := h * 31 + peek64(z) * 7 + peek64(z + 8);
  return 100 + ((h >> 17) & 127);
}
LYX
"$LYXC" -O2 "$T/g.lyx" -o "$T/gx" > /dev/null 2>&1; "$T/gx"; sollrc=$?
"$LYXC" -O2 --target=lyxos "$T/g.lyx" -o "$T/g.lbf" > /dev/null 2>&1
printf 'import src.tools.lbf.loader;\nfn main(): int64 { lbf_run("%s/g.lbf"c); return 111; }\n' "$T" > "$T/r.lyx"
LYX_STD_PATH="$ROOT/std" "$LYXC" --std-path="$ROOT" "$T/r.lyx" -o "$T/r" > /dev/null 2>&1
(ulimit -v 4000000; timeout 20 "$T/r" > /dev/null 2>&1); istrc=$?
[ "$sollrc" -ge 100 ] && [ "$istrc" = "$sollrc" ] && ok "lyxos fuehrt alle Kerne aus: Pruefzahl $istrc wie x86-64" || no "lyxos-Kerne" "lyxos rc=$istrc, x86 rc=$sollrc"

# dasselbe aus einer eigenen Unit, und eine erkannte Schleife INNERHALB einer Unit
printf 'pub fn MxSin(x: f64): f64 { return x + 1.0; }\n' > "$T/meins.lyx"
sed 's/^fn MxSin.*$/import meins;/' "$T/u.lyx" > "$T/u2.lyx"
printf 'import std.mathx;\npub fn Kern(a: int64, c: int64, n: int64): void {\n  for i := 0 to n - 1 do { pokef64(c + i * 8, MxSin(peekf64(a + i * 8))); }\n}\n' > "$T/kern.lyx"
printf 'import std.io;\nimport std.alloc;\nimport kern;\nfn main(): int64 {\n  var a: int64 := alloc(80); var c: int64 := alloc(80); var i: int64 := 0;\n  while (i < 8) { pokef64(a + i * 8, 1.0); i := i + 1; }\n  Kern(a, c, 8);\n  PrintIntLn((peekf64(c + 56) * 1000000.0) as int64);\n  return 0;\n}\n' > "$T/u3.lyx"
"$LYXC" --std-path=. -I "$T" "$T/u2.lyx" -o "$T/u2" > "$T/c2.log" 2>&1
got=$("$T/u2" 2>&1); [ "$got" = 2000 ] && ok "MxSin aus eigener Unit wird gerufen (2000)" || no "eigene Unit" "$got $(tail -3 "$T/c2.log")"
"$LYXC" --std-path=. -I "$T" "$T/u3.lyx" -o "$T/u3" > "$T/c3.log" 2>&1
got=$("$T/u3" 2>&1); [ "$got" = 841470 ] && ok "erkannte Schleife in importierter Unit: sin(1) = 0.841470" || no "Schleife in Unit" "$got $(tail -3 "$T/c3.log")"

echo "---- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
