#!/usr/bin/env bash
# tests/x86_fp_bitgleich_4030_test.sh -- #4030: was "bitgleich" heisst, gemessen.
# Elementweise vektorisierte Schleifen (ohne Annotation) liefern dieselben BITS wie
# die skalare Fassung, auch bei NaN-Nutzlasten, sNaN, Inf, -0.0 und Subnormalen
# (Zeiger und Arrays, f64 und f32). Der Maschinencode ist NICHT derselbe, und die
# Summen ordnen nur unter @fp_reassoc um. Dazu: die x86-64-Ziele Linux, win64 und
# macosx64 tragen die gepackte Reduktion. arm64/riscv64 gehen den IR-Weg, den
# diese Erkennung nicht erreicht (#2875); das prueft dieser Test nicht.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$ROOT/tests/lib/lyxc_guard.sh"; . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

python3 -I - "$T/n.lyx" <<'PY'
import sys
forms = {"add": "A + B", "sub": "A - B", "mul": "A * B", "div": "A / B", "mad": "A * B + D", "msd": "A * B - D"}
tab64 = [0x3FF0000000000000, 0x7FF8000000000001, 0xFFF8000000000002, 0x7FF0000000000003, 0x7FF0000000000000, 0xFFF0000000000000,
         0, 0x8000000000000000, 0x4008000000000000, 0xC000000000000000, 0x7FF8000000000004, 1]
tab32 = [0x3F800000, 0x7FC00001, 0xFFC00002, 0x7F800003, 0x7F800000, 0xFF800000, 0, 0x80000000, 0x40400000, 0xC0000000, 0x7FC00004, 1]
out = "import std.io;\nimport std.alloc;\nvar V: [12]int64;\nvar W: [12]int64;\nvar diff: int64 := 0;\nvar total: int64 := 0;\n"
calls = []
sperre = (("e", ""), ("r", "var nix: int64 := 0; "))
for art, typ, w, tab in (("ptr", "f64", 8, "V"), ("ptr", "f32", 4, "W"), ("arr", "f64", 8, "V"), ("arr", "f32", 4, "W")):
    for fn, e in forms.items():
        name = fn + art + typ
        load, store = ("peekf64", "pokef64") if w == 8 else ("peek32f", "poke32f")
        for tag, sp in sperre:
            if art == "ptr":
                body = e.replace("A", "%s(a + i*%d)" % (load, w)).replace("B", "%s(b + i*%d)" % (load, w)).replace("D", "%s(d + i*%d)" % (load, w))
                out += "fn %s_%s(a: int64, b: int64, c: int64, d: int64): void { var i: int64 := 0; while (i < 64) { %s%s(c + i*%d, %s); i := i + 1; } }\n" % (tag, name, sp, store, w, body)
            else:
                body = e.replace("A", "a[i]").replace("B", "b[i]").replace("D", "d[i]")
                out += "fn %s_%s(a: [64]%s, b: [64]%s, c: [64]%s, d: [64]%s): void { for i := 0 to 63 do { %sc[i] := %s; } }\n" % (tag, name, typ, typ, typ, typ, sp, body)
        if art == "ptr":
            decl = "var a: int64 := alloc(512); var b: int64 := alloc(512); var c: int64 := alloc(512); var c2: int64 := alloc(512); var d: int64 := alloc(512);\n  var pa: int64 := a; var pb: int64 := b; var pc: int64 := c; var pc2: int64 := c2; var pd: int64 := d;"
        else:
            decl = "var a: [64]%s; var b: [64]%s; var c: [64]%s; var c2: [64]%s; var d: [64]%s;\n  var pa: int64 := (a as int64) + 16; var pb: int64 := (b as int64) + 16; var pc: int64 := (c as int64) + 16; var pc2: int64 := (c2 as int64) + 16; var pd: int64 := (d as int64) + 16;" % ((typ,) * 5)
        p, q = "poke%d" % (w * 8), "peek%d" % (w * 8)
        out += """fn t_%s(): void {
  %s
  var k: int64 := 0; while (k < 64) { %s(pa + k*%d, %s[k %% 12]); %s(pb + k*%d, %s[(k/12 + k) %% 12]); %s(pd + k*%d, %s[(k*7 + 3) %% 12]); k := k + 1; }
  e_%s(a, b, c, d); r_%s(a, b, c2, d);
  k := 0; while (k < 64) { total := total + 1; if (%s(pc + k*%d) != %s(pc2 + k*%d)) { diff := diff + 1; Print("ABW %s "c); PrintIntLn(k); } k := k + 1; }
}
""" % (name, decl, p, w, tab, p, w, tab, p, w, tab, name, name, q, w, q, w, name)
        calls.append("t_%s();" % name)
out += "fn main(): int64 {\n  " + "\n  ".join("V[%d] := 0x%X; W[%d] := 0x%X;" % (i, tab64[i], i, tab32[i]) for i in range(12))
out += "\n  " + "\n  ".join(calls) + '\n  Print("total "c); PrintInt(total); Print(" diff "c); PrintIntLn(diff); return 0;\n}\n'
open(sys.argv[1], "w").write(out)
PY

if (ulimit -v 8000000; "$LYXC" --std-path="$ROOT" -O2 --compile-profile="$T/p.json" --compile-profile-level=detailed "$T/n.lyx" -o "$T/n" > "$T/c.log" 2>&1); then
  r="$(timeout 60 "$T/n" | tail -3)"
  [ "$r" = "total 1536 diff 0" ] && ok "24 Formen x 64 Elemente: Bits gleich, auch NaN-Nutzlasten" || no "Bits" "$r"
  z="$(grep -o '"outcome":"applied","reason_code":"[A-Z_]*","function":"e_[a-z0-9]*"' "$T/p.json" | wc -l)"
  [ "$z" = 24 ] && ok "alle 24 Formen wirklich vektorisiert" || no "vektorisiert" "$z statt 24"
else no "uebersetzt nicht" "$(grep -v '^ ' "$T/c.log" | tail -5)"; fi

cat > "$T/s.lyx" <<'LYX'
import std.alloc;
@fp_reassoc(true)
fn summe(a: int64, n: int64): f64 {
  var s: f64 := 0.0; var i: int64 := 0;
  while (i < n) { s := s + peekf64(a + i*8); i := i + 1; }
  return s;
}
fn main(): int64 {
  var a: int64 := alloc(800); var i: int64 := 0;
  while (i < 100) { pokef64(a + i*8, i as f64); i := i + 1; }
  return summe(a, 100) as int64 - 4950;
}
LYX
for t in x86_64 win64 macosx64; do   # addpd xmm3, xmm0
  "$LYXC" --std-path="$ROOT" -O2 --target=$t "$T/s.lyx" -o "$T/s_$t" > /dev/null 2>&1
  [ "$(xxd -p "$T/s_$t" 2>/dev/null | tr -d '\n' | grep -c 660f58d8)" = 1 ] && ok "$t: gepackte Reduktion" || no "$t" "kein addpd"
done

echo "---- $PASS PASS, $FAIL FAIL"
[ $FAIL = 0 ]
