#!/usr/bin/env bash
# tests/x86_vektor_formen_4029_test.sh -- #4029: die Kernerkennung (cg_vfErkennen)
# nimmt f32-Arrays in Summen und a*b+c, step/downto/while abwaerts, globale Arrays
# und c[i] := a[i] OP b[i] auf Ganzzahl-Arrays. Gemessen: (1) WERTE bitgleich zur
# selben Rechnung in unerkannter Form (eine int64-Deklaration im Rumpf sperrt die
# Erkennung), Laengen 0..40, Ziel == Quelle; (2) Befehle am Erzeugnis, beide Seiten.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$ROOT/tests/lib/lyxc_guard.sh"; . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

python3 -I - "$T/e.lyx" <<'PY'
import sys
# name -> (Annotation, Typ, Fuellwert, Schleife mit %s fuer den Sperr-Vorspann)
F = lambda body: "for i := 0 to n - 1 do { %s" + body + " }"
formen = {}
# f32-Felder: a*b+c, a*b-c (ohne Freigabe: in f64, bitgleich), Summe, Skalarprodukt
formen["f32fma"]  = ("", "f32", F("c[i] := a[i] * b[i] + d[i];"))
formen["f32fms"]  = ("", "f32", F("c[i] := a[i] * b[i] - d[i];"))
formen["f32sum"]  = ("@fp_reassoc(true)\n", "f32", F("s := s + a[i];"))
formen["f32dot"]  = ("@fp_reassoc(true)\n", "f32", F("s := s + a[i] * b[i];"))
formen["f32sdn"]  = ("@fp_reassoc(true)\n", "f32", "for i := n - 1 downto 0 do { %ss := s + a[i]; }")
formen["f32down"] = ("", "f32", "for i := n - 1 downto 0 do { %sc[i] := a[i] / b[i]; }")
formen["f32step"] = ("", "f32", "for i := 1 to n - 1 step 3 do { %sc[i] := a[i] + b[i]; }")
formen["f64down"] = ("", "f64", "for i := n - 1 downto 0 do { %sc[i] := a[i] - b[i]; }")
formen["f64step"] = ("", "f64", "var i: int64 := 0; while (i < n) { %sc[i] := a[i] * b[i] + d[i]; i := i + 2; }")
formen["f64sdn"]  = ("@fp_reassoc(true)\n", "f64", "var i: int64 := n - 1; while (i >= 0) { %ss := s + a[i] * b[i]; i := i - 1; }")
for t in ("int8", "uint8", "int16", "uint16", "int32", "uint32", "int64", "uint64"):
    for on, op in (("add", "+"), ("sub", "-"), ("and", "&"), ("or", "|"), ("xor", "^")):
        formen["%s%s" % (t, on)] = ("", t, F("c[i] := a[i] %s b[i];" % op))
for t in ("int16", "uint16"):
    formen["%smul" % t] = ("", t, F("c[i] := a[i] * b[i];"))

# Ziel == Quelle (in place)
formen["f32inpl"] = ("", "f32", "for i := n - 1 downto 0 do { %sc[i] := c[i] + a[i]; }")
formen["f64inpl"] = ("", "f64", "var i: int64 := 0; while (i < n) { %sc[i] := a[i] * c[i] + d[i]; i := i + 3; }")
formen["intinpl"] = ("", "int32", F("c[i] := c[i] + a[i];"))
# `i > MaxInt` laeuft nie; der Zuschlag der Schranke darf nicht ueberlaufen
formen["wmax"]    = ("", "f64", "var i: int64 := n - 1; while (i > 9223372036854775807) { %sc[i] := a[i] + b[i]; i := i - 1; }")
for t in ("int8", "int16", "int32", "int64", "uint64"):
    formen[t + "copy"] = ("", t, F("c[i] := a[i];"))
    formen[t + "fill"] = ("", t, F("c[i] := 77;"))
formen["int64sum"]  = ("", "int64", "var t: int64 := 5; " + F("t := t + a[i];") + " c[0] := t;")
formen["uint64sum"] = ("", "uint64", "var t: uint64 := 5; var i: int64 := 0; while (i < n) { %st := t + a[i]; i := i + 1; } c[0] := t;")
for t in ("int32", "uint32"):
    formen[t + "mul"] = ("", t, F("c[i] := a[i] * b[i];"))
for t in ("int16", "uint16", "int32", "uint32"):
    formen[t + "mad"] = ("", t, F("c[i] := a[i] * b[i] + d[i];"))
    formen[t + "msd"] = ("", t, F("c[i] := a[i] * b[i] - d[i];"))
formen["int32madin"] = ("", "int32", F("c[i] := a[i] * b[i] + c[i];"))
for t in ("int8", "uint8", "int16", "uint16", "int32", "uint32"):
    formen[t + "sum"] = ("", t, "var u: int64 := 5; " + F("u := u + a[i];") + " s := u as f64;")
for t in ("int8", "uint8", "int16", "int32", "int64", "uint64"):
    formen[t + "fneg"] = ("", t, F("c[i] := -3;"))
    formen[t + "fvar"] = ("", t, "var w: int64 := n * 1234567 - 9876543210; " + F("c[i] := w;"))
out = "import std.io;\n"
main = []
for name, (ann, t, loop) in formen.items():
    fl = t[0] == "f"
    for tag, sperre in (("e", ""), ("r", "var nix: int64 := 0; ")):
        out += "%sfn %s_%s(n: int64): void {\n" % (ann, tag, name)
        out += "  var a: [40]%s; var b: [40]%s; var c: [40]%s; var d: [40]%s; var s: f64 := 0.0;\n" % (t, t, t, t)
        out += "  var k: int64 := 0; while (k < 40) {\n"
        if fl:
            # Summen: ganzzahlig, damit die Umordnung exakt bleibt
            if "s :=" in loop:
                out += "    a[k] := (k * 7 - 90) as f64; b[k] := (k % 11 - 5) as f64; d[k] := 1.0; c[k] := 0.0;\n"
            else:
                out += "    a[k] := (k * 7 - 90) as f64 * 0.1; b[k] := 1.0 / (k + 3) as f64; d[k] := (k - 17) as f64 / 7.0; c[k] := 0.5;\n"
        else:
            out += "    a[k] := (k * 2654435761 - 90) as %s; b[k] := (k * 40503 + 0x7F7F7F7F7F7F) as %s; c[k] := 5 as %s; d[k] := (k * 911 - 3000000000) as %s;\n" % (t, t, t, t)
        out += "    k := k + 1; }\n"
        out += "  " + (loop % sperre) + "\n"
        out += "  var h: int64 := 0; var j: int64 := 0; while (j < 40) {\n"
        out += ("    h := h * 1099511628211 + @c[j] - @c[j] + 0;\n" if False else "")
        if fl:
            out += "    var v: f64 := c[j]; h := h * 1099511628211 + peek64(@v); j := j + 1; }\n"
            out += "  h := h + peek64(@s);\n"
        else:
            out += "    h := h * 1099511628211 + (c[j] as int64); j := j + 1; }\n  h := h + peek64(@s);\n"
        out += "  PrintInt(h); PrintLn();\n}\n"
    main.append(name)
# globale Arrays
out += "var GA: [40]f64; var GB: [40]f64; var GC: [40]f64; var GI: [40]int32; var GJ: [40]int32; var GK: [40]int32;\n"
for tag, sperre in (("e", ""), ("r", "var nix: int64 := 0; ")):
    out += "fn %s_glob(n: int64): void {\n" % tag
    out += "  var k: int64 := 0; while (k < 40) { GA[k] := k as f64 * 0.1; GB[k] := 1.0 / (k + 3) as f64; GC[k] := 0.0; GI[k] := (k * 99999999) as int32; GJ[k] := k as int32; GK[k] := 0 as int32; k := k + 1; }\n"
    out += "  for i := 0 to n - 1 do { %sGC[i] := GA[i] + GB[i]; }\n" % sperre
    out += "  for i := 0 to n - 1 do { %sGK[i] := GI[i] + GJ[i]; }\n" % sperre
    out += "  var h: int64 := 0; var j: int64 := 0; while (j < 40) { var v: f64 := GC[j]; h := h * 31 + peek64(@v) + (GK[j] as int64); j := j + 1; }\n"
    out += "  PrintInt(h); PrintLn();\n}\n"
main.append("glob")
# Schranke: con bzw. globales int64 (Lauflaenge steht im Global GN)
out += "con KB: int64 := 29;\nvar GN: int64 := 0;\nvar BA: [40]f64; var BC: [40]f64; var BD: [40]f64;\n"
for tag, sperre in (("e", ""), ("r", "var nix: int64 := 0; ")):
    for nm, bound in (("bcon", "KB"), ("bglob", "GN")):
        out += "fn %s_%s(n: int64): void {\n  GN := n;\n" % (tag, nm)
        out += "  var k: int64 := 0; while (k < 40) { BA[k] := k as f64 * 0.1; BC[k] := 0.25; k := k + 1; }\n"
        out += "  var i: int64 := 0; while (i < %s) { %sBC[i] := BA[i] * BA[i]; i := i + 1; }\n" % (bound, sperre)
        out += "  var h: int64 := 0; var j: int64 := 0; while (j < 40) { var v: f64 := BC[j]; h := h * 31 + peek64(@v); j := j + 1; }\n"
        out += "  PrintInt(h); PrintLn();\n}\n"
main += ["bcon", "bglob"]
out += "fn main(): int64 {\n  var n: int64 := 0; while (n <= 40) {\n"
for m in main:
    out += "    Print(\"%s \"c); e_%s(n); Print(\"%s \"c); r_%s(n);\n" % (m, m, m, m)
out += "    n := n + 1; }\n  return 0;\n}\n"
open(sys.argv[1], "w").write(out)
PY

if (ulimit -v 8000000; "$LYXC" --std-path="$ROOT" -O2 "$T/e.lyx" -o "$T/e" > "$T/c.log" 2>&1); then
  (ulimit -v 8000000; timeout 60 "$T/e" > "$T/x.txt" 2>&1); rc=$?
  # je Form stehen e- und r-Zeile direkt untereinander
  abw="$(python3 -I -c '
import sys
z = open(sys.argv[1]).read().split("\n")
z = [l for l in z if l]
print(" ".join(sorted({z[i].split()[0] for i in range(0, len(z) - 1, 2) if z[i] != z[i+1]})), len(z))' "$T/x.txt")"
  [ $rc = 0 ] && [ "$abw" = " 8200" ] && ok "Werte: 100 Formen x 41 Laengen bitgleich zur skalaren Fassung" || no "Werte" "rc=$rc $abw"
else no "uebersetzt nicht" "$(grep -v '^ ' "$T/c.log" | tail -5)"; fi

if "$LYXC" --std-path="$ROOT" -O2 --emit=obj "$T/e.lyx" -o "$T/e.o" > /dev/null 2>&1; then
  objdump -d --no-show-raw-insn "$T/e.o" > "$T/e.s"
  hat() { awk -v f="<$1>:" 'index($0,f){p=1;next} /^$/{p=0} p' "$T/e.s" | grep -cwE "$2"; }
  miss=""
  for p in f32fma:mulpd f32fms:subpd f32sum:addpd f32dot:mulpd f32sdn:movhpd\|unpcklps f32down:divpd f32step:addpd \
           f64down:movhpd f64step:movhpd f64sdn:mulpd int8add:paddb uint8sub:psubb int16mul:pmullw int32add:paddd \
           uint32xor:pxor int64sub:psubq uint64add:paddq int16and:pand int8or:por glob:addpd glob:paddd bcon:mulpd bglob:mulpd \
           int8copy:movdqu int16copy:movdqu int32copy:movdqu int64copy:movdqu int8fill:movdqu int16fill:punpcklqdq int32fill:movdqu int64fill:movdqu uint64fill:punpcklqdq int64sum:paddq uint64sum:paddq int32mul:pmuludq uint32mul:pmuludq int16mad:pmullw uint16msd:psubw int32mad:pmuludq int32msd:psubd uint32mad:paddd int8sum:pcmpgtb uint8sum:punpcklbw int16sum:pcmpgtw uint16sum:punpcklwd int32sum:pcmpgtd uint32sum:punpckldq int8fneg:punpcklqdq uint8fvar:punpcklqdq int16fvar:punpcklqdq int32fneg:movdqu int32fvar:punpcklqdq int64fvar:punpcklqdq; do
    f=${p%%:*}; i=${p#*:}
    [ "$(hat e_$f "$i")" -gt 0 ] || miss="$miss e_$f($i)"
    [ "$(hat r_$f "$i")" = 0 ] || miss="$miss r_$f($i!)"
  done
  [ -z "$miss" ] && ok "Vektorbefehle in den erkannten Formen, keine in den Referenzen" || no "Befehle" "$miss"
else no "obj" "uebersetzt nicht"; fi

# Rohe Zeiger mit Teilueberlappung bei downto/step, und Raender der Zaehlung.
# e_* (erkannt) gegen r_* (Fuellanweisung sperrt die Erkennung): gleiche Bytes.
python3 -I - "$T/u.lyx" <<'PY'
import sys
def fn(name, kopf, rumpf, sperre):
    return "fn %s(a: int64, b: int64, c: int64, d: int64, n: int64, m: int64) {\n  %s%s { %s }\n}\n" % (name, sperre, kopf, rumpf)
A = "pokef64(c + i*8, peekf64(a + i*8) + peekf64(b + i*8));"
M = "poke32f(c + i*4, peek32f(a + i*4) * peek32f(b + i*4) + peek32f(d + i*4));"
F = "pokef64(c + i*8, peekf64(a + i*8) * peekf64(b + i*8) - peekf64(d + i*8));"
forms = {
 "down": ("var i: int64 := n - 1; ", "while (i >= 0)", A + " i := i - 1;"),
 "step": ("var i: int64 := 0; ", "while (i < n)", F + " i := i + 3;"),
 "fdn":  ("var i: int64 := n - 1; ", "while (i >= 0)", M + " i := i - 1;"),
 "gtm":  ("var i: int64 := n - 1; ", "while (i > m)", A + " i := i - 1;"),
 "gtk":  ("var i: int64 := n - 1; ", "while (i > m - 1)", A + " i := i - 1;"),
 "hoch": ("var i: int64 := m; ", "while (i < n)", F + " i := i + 2;"),
 "hfma": ("var i: int64 := m; ", "while (i < n)", M + " i := i + 1;"),
 "uab":  ("var i: uint64 := 19; ", "while (i > m)", A + " i := i - 1;"),
}
out = "import std.alloc;\nimport std.io;\n"
for n, (vor, k, r) in forms.items():
    out += fn("e_" + n, k, r, vor) + fn("r_" + n, k, r.replace(" i := i ", " var nix: int64 := 0; i := i "), vor)
out += "fn neu(): int64 { var p: int64 := alloc(1024); var k: int64 := 0; while (k < 128) { pokef64(p + k*8, (k * 7 - 90) as f64 * 0.25); k := k + 1; } return p; }\n"
out += "fn gleich(x: int64, y: int64): int64 { var k: int64 := 0; while (k < 128) { if (peek64(x + k*8) != peek64(y + k*8)) { return 0; } k := k + 1; } return 1; }\n"
out += "fn main(): int64 {\n  var f: int64 := 0; var max: int64 := 9223372036854775807; var min: int64 := 0 - max - 1;\n"
rufe = []
for n in ("down", "step", "fdn"):
    for ziel in (512, 8, 264, 776, 16, 4):
        for nn in (0, 1, 2, 7, 20):
            rufe.append((n, ziel, str(nn), "0"))
rufe += [("gtm", 512, "20", "max"), ("gtk", 512, "20", "min"), ("gtk", 512, "20", "0"), ("gtm", 512, "20", "3"),
         ("hoch", 512, "20", "max"), ("hoch", 512, "max", "max"), ("hfma", 512, "20", "max"),
         ("uab", 512, "20", "0 - 1")]
for n, ziel, nn, m in rufe:
    e = "e_%s(x, x+256, x+%d, x+768, %s, %s)" % (n, ziel, nn, m)
    r = "r_%s(y, y+256, y+%d, y+768, %s, %s)" % (n, ziel, nn, m)
    out += '  { var x: int64 := neu(); var y: int64 := neu(); %s; %s; if (gleich(x, y) == 0) { f := f + 1; PrintStr("%s %d %s %s\\n"c); } }\n' % (e, r, n, ziel, nn, m)
out += "  PrintInt(f); PrintLn(); return 0;\n}\n"
open(sys.argv[1], "w").write(out)
PY
if "$LYXC" --std-path="$ROOT" -O2 "$T/u.lyx" -o "$T/u" > "$T/u.log" 2>&1; then
  r="$("$T/u" 2>&1)"; rc=$?
  [ $rc = 0 ] && [ "$r" = 0 ] && ok "Teilueberlappung und Zaehlraender wie skalar" || no "Ueberlappung/Rand" "rc=$rc $(echo "$r" | head -5 | tr '\n' ';')"
else no "u.lyx" "uebersetzt nicht: $(head -3 "$T/u.log")"; fi

# @redundant liest per Mehrheit: eine solche Schranke bleibt skalar.
printf '%s\n' '@redundant var GN: int64 := 20;' 'var GB: [40]f64; var GC: [40]f64;' \
  'fn l(): void { var i: int64 := 0; while (i < GN) { GC[i] := GB[i] + GB[i]; i := i + 1; } }' 'fn main(): int64 { l(); return 0; }' > "$T/r.lyx"
"$LYXC" --std-path="$ROOT" -O2 --compile-profile="$T/r.json" --compile-profile-level=detailed "$T/r.lyx" -o "$T/r" > /dev/null 2>&1
[ -x "$T/r" ] && ! grep -q '"outcome":"applied"' "$T/r.json" && ok "@redundant-Schranke bleibt skalar" || no "@redundant" "vektorisiert oder nicht uebersetzt"

echo "---- $PASS PASS, $FAIL FAIL"
[ $FAIL = 0 ]
