#!/usr/bin/env bash
# tests/x86_feldschranke_4029_test.sh -- #4029: Vektorkerne nehmen `obj.n` als
# Schranke. e_* (erkannt) gegen r_* (Fuellanweisung sperrt), Werte und Befehle.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$ROOT/tests/lib/lyxc_guard.sh"; . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

python3 -I - "$T/k.lyx" <<'PY'
import sys
kopf = """import std.io;
import std.alloc;
type K = class { x: int64; n: int64; lo: int64; f: f64;
  fn Create() { self.x := 0; self.n := 0; self.lo := 0; self.f := 7.0; } };
"""
forms = {
 "lt":  "var i: int64 := 0; while (i < o.n) { %sc[i] := a[i] + b[i]; i := i + 1; }",
 "le":  "var i: int64 := 0; while (i <= o.n) { %sc[i] := a[i] * b[i]; i := i + 1; }",
 "for": "for i := 0 to o.n - 1 do { %sc[i] := a[i] - b[i]; }",
 "dn":  "var i: int64 := 39; while (i >= o.lo) { %sc[i] := a[i] + b[i]; i := i - 1; }",
 "sum": "var i: int64 := 0; while (i < o.n) { %ss := s + a[i]; i := i + 1; }",
}
out = kopf; main = []
for name, loop in forms.items():
    for tag, sperre in (("e", ""), ("r", "var nix: int64 := 0; ")):
        out += "@fp_reassoc(true)\nfn %s_%s(o: K): void {\n  var a: [40]f64; var b: [40]f64; var c: [40]f64; var s: f64 := 0.0;\n" % (tag, name)
        out += "  var k: int64 := 0; while (k < 40) { a[k] := (k * 3 - 20) as f64; b[k] := (k % 5) as f64; c[k] := 0.5; k := k + 1; }\n"
        out += "  " + (loop % sperre) + "\n"
        out += "  var h: int64 := peek64(@s); var j: int64 := 0; while (j < 40) { var v: f64 := c[j]; h := h * 1099511628211 + peek64(@v); j := j + 1; }\n"
        out += "  PrintInt(h); PrintLn();\n}\n"
    main.append(name)
# Ein Ziel als roher Zeiger kann das Feld selbst treffen: dort bleibt es skalar.
for tag, sperre in (("e", ""), ("r", "var nix: int64 := 0; ")):
    out += "fn %s_alias(o: K, a: int64, c: int64): void { var i: int64 := 0; while (i < o.n) { %spokef64(c + i*8, peekf64(a + i*8) + peekf64(a + i*8)); i := i + 1; } PrintInt(i * 7); PrintLn(); }\n" % (tag, sperre)
# Eine f64-Schranke (Feld wie Local) ist keine Ganzzahl: skalar.
for tag, sperre in (("e", ""), ("r", "var nix: int64 := 0; ")):
    for n, par, sch in (("ffeld", "o: K", "o.f"), ("flocal", "m: f64", "m")):
        out += "@fp_reassoc(true)\nfn %s_%s(%s): void { var a: [40]f64; var s: f64 := 0.0; var k: int64 := 0; while (k < 40) { a[k] := 1.0; k := k + 1; }\n" % (tag, n, par)
        out += "  var i: int64 := 0; while (i < %s) { %ss := s + a[i]; i := i + 1; } PrintInt((s as int64) * 100 + i); PrintLn(); }\n" % (sch, sperre)
out += "fn bytes(p: int64, q: int64, m: f64): void { var i: int64 := 0; while (i < m) { poke8(p + i, 7); i := i + 1; }\n"
out += "  i := 0; while (i < m) { poke8(q + i, peek8(p + i)); i := i + 1; } var s: int64 := 0; i := 0; while (i < m) { s := s + peek8(q + i); i := i + 1; } PrintInt(s); PrintLn(); PrintInt(i * 7); PrintLn(); }\n"
out += "fn main(): int64 {\n  bytes(alloc(4096), alloc(4096), 40.0);\n  var o: K := new K();\n  e_ffeld(o); r_ffeld(o); e_flocal(7.0); r_flocal(7.0);\n"
for nn in (0, 1, 2, 3, 7, 16, 39):
    out += "  o.n := %d; o.lo := %d;\n" % (nn, nn)
    for n in main:
        out += "  e_%s(o); r_%s(o);\n" % (n, n)
out += "  var z: int64 := alloc(512); var k: int64 := 0; while (k < 64) { pokef64(z + k*8, 0.0); k := k + 1; }\n"
out += "  o.n := 9; e_alias(o, z, (o as int64)); o.n := 9; r_alias(o, z, (o as int64));\n  return 0;\n}\n"
open(sys.argv[1], "w").write(out)
PY
if "$LYXC" --std-path="$ROOT" -O2 "$T/k.lyx" -o "$T/k" > "$T/log" 2>&1; then
  "$T/k" > "$T/x" 2>&1; rc=$?
  abw="$(python3 -I -c 'import sys; z=open(sys.argv[1]).read().split(); print(sum(z[i]!=z[i+1] for i in range(0,len(z)-1,2)), len(z))' "$T/x")"
  [ $rc = 0 ] && [ "$abw" = "0 78" ] && ok "Werte wie skalar (5 Formen x 7 Laengen, Alias)" || no "Werte" "rc=$rc $abw"
else no "k.lyx" "$(head -3 "$T/log")"; fi
if "$LYXC" --std-path="$ROOT" -O2 --emit=obj "$T/k.lyx" -o "$T/k.o" > /dev/null 2>&1; then
  objdump -d --no-show-raw-insn "$T/k.o" > "$T/dis"
  hat() { awk -v f="<$1>:" '$2==f{p=1;next} /^[0-9a-f]+ </{p=0} p' "$T/dis" | grep -cE "$2"; }
  miss=""
  for p in lt:addpd le:mulpd for:subpd dn:addpd sum:addpd; do
    f=${p%%:*}; i=${p#*:}
    [ "$(hat e_$f "$i")" -gt 0 ] || miss="$miss e_$f($i)"
    [ "$(hat r_$f "$i")" = 0 ] || miss="$miss r_$f($i!)"
  done
  [ "$(hat e_alias addpd)" = 0 ] || miss="$miss e_alias(addpd!)"
  [ -z "$miss" ] && ok "Vektorbefehle mit Feldschranke, keine beim rohen Ziel" || no "Befehle" "$miss"
else no "obj" "uebersetzt nicht"; fi

echo "---- $PASS PASS, $FAIL FAIL"
[ $FAIL = 0 ]
