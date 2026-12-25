#!/usr/bin/env bash
# tests/fp_vektor_2894_2895_test.sh — #2894 (@fp_reassoc/@fp_contract,
# Gleitkomma-Vektorisierung) und #2895 (gepacktes FMA).
#
# Gemessen werden Werte UND Befehle am Erzeugnis, jeweils beide Seiten:
#   1. Elementweise + - * / (f64/f32) und a*b+-c, mit Rest, Startindex und
#      Ueberlappung (c==a, c==a+1, c==d ...) bitgleich zur skalaren Schleife
#      (`i := 1 + i` erkennt kein Vektorisierer und dient als Referenz).
#   2. Reduktion nur unter @fp_reassoc; ohne sie kein addpd, eigener Grund.
#      1e16 + 32x1.0 weicht zwischen Vektor und Skalar ab (sonst misst der
#      Versuch nichts).
#   3. vfmadd nur mit @fp_contract UND fma-Zusage; Ergebnis bitgleich MathFma,
#      ohne Zusage/Freigabe zweimal gerundet.
#   4. Falsche Schreibweisen weisen laut ab.
#   5. arm64/riscv64 (Freigabe ist Erlaubnis, dort ohne Wirkung): strikte Werte.
# Exit 77 = x86-64 fehlt bzw. kein python3/objdump.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
for t in python3 objdump; do command -v "$t" >/dev/null || { echo "SKIP: $t fehlt"; exit 77; }; done
[ "$(uname -m)" = x86_64 ] || { echo "SKIP: braucht x86-64"; exit 77; }
grep -qw fma /proc/cpuinfo && HWFMA=1 || HWFMA=0
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0; PASS=0
ok()  { PASS=$((PASS+1)); echo "  PASS $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }
baue() { "$LYXC" "$1" --std-path="$ROOT" --opt=O2 "${@:3}" -o "$2" >"$TMP/log" 2>&1; }
zahl() { objdump -D -b binary -mi386:x86-64 "$1" | grep -cwE "$2"; }

python3 - "$TMP/k.lyx" <<'PY'
import sys
body, main, paare, reds = [], [], [], []
def mapk(name, w, expr, anno="", ref=False):
    pk = "peekf64" if w == 8 else "peek32f"
    po = "pokef64" if w == 8 else "poke32f"
    e = expr
    for q in "ABD":
        e = e.replace(q, "%s(%s + i*%d)" % (pk, q.lower(), w))
    step = "i := 1 + i;" if ref else "i := i + 1;"
    return ("%sfn %s(a: int64, b: int64, c: int64, d: int64, n: int64, von: int64) {\n"
            "  var i: int64 := von;\n  while (i < n) { %s(c + i*%d, %s); %s }\n}\n") % (anno, name, po, w, e, step)
for w, t in ((8, "d"), (4, "f")):
    for n, e in (("add", "A + B"), ("sub", "A - B"), ("mul", "A * B"), ("dv", "A / B")):
        body += [mapk(n+t, w, e), mapk(n+t+"_r", w, e, ref=True)]
        paare.append((n+t, n+t+"_r", w))
    for n, e in (("ma", "A * B + D"), ("ms", "A * B - D")):
        body += [mapk(n+t+"_o", w, e), mapk(n+t+"_r", w, e, ref=True)]
        paare.append((n+t+"_o", n+t+"_r", w))
def red(name, w, dot, anno, ref=False):
    pk = "peekf64" if w == 8 else "peek32f"
    g = "%s(a + i*%d)" % (pk, w) + (" * %s(b + i*%d)" % (pk, w) if dot else "")
    step = "i := 1 + i;" if ref else "i := i + 1;"
    return ("%sfn %s(a: int64, b: int64, n: int64, s0: f64): f64 {\n  var s: f64 := s0;\n  var i: int64 := 0;\n"
            "  while (i < n) { s := s + %s; %s }\n  return s;\n}\n") % (anno, name, g, step)
for w, t in ((8, "d"), (4, "f")):
    for dot, n in ((False, "sum"), (True, "dot")):
        body += [red(n+t, w, dot, "@fp_reassoc(true)\n"), red(n+t+"_o", w, dot, ""), red(n+t+"_r", w, dot, "", ref=True)]
        reds.append((n+t, w))
main.append("""fn gl(x: int64, y: int64, bytes: int64): int64 {
  var i: int64 := 0;
  while (i < bytes) { if (peek8(x + i) != peek8(y + i)) { return 0; } i := i + 1; }
  return 1;
}
fn bits(x: f64): int64 { var p: int64 := alloc(8); pokef64(p, x); return peek64(p); }
fn wert(i: int64, q: int64): f64 {
  var v: f64 := ((i * 7919 + q * 104729) % 1009 - 504) as f64;
  var t: f64 := ((i * 31 + q) % 997 + 1) as f64;
  var r: f64 := v / t;
  if ((i + q) % 11 == 0) { r := r * 1000000000000.0; }
  if ((i + q) % 13 == 0) { r := r / 1000000000000.0; }
  return r;
}
fn fuelle(p: int64, q: int64, n: int64, w: int64) {
  var i: int64 := 0;
  while (i < n) { if (w == 8) { pokef64(p + i*8, wert(i, q)); } else { poke32f(p + i*4, wert(i, q)); } i := i + 1; }
}
fn neu(w: int64): int64 {
  var x: int64 := alloc(3072);
  fuelle(x, 1, 101, w); fuelle(x + 1024, 2, 101, w); fuelle(x + 2048, 3, 101, w);
  return x;
}
fn main(): int64 {
  var fehler: int64 := 0;
""")
for k, ref, w in paare:
    for nn in (0, 1, 2, 3, 4, 5, 7, 8, 9, 100):
        for von in (0, 3):
            main.append("  { var x: int64 := neu(%d); var y: int64 := neu(%d); var c: int64 := alloc(1024); var r: int64 := alloc(1024); fuelle(c, 9, 101, %d); fuelle(r, 9, 101, %d); %s(x, x+1024, c, x+2048, %d, %d); %s(y, y+1024, r, y+2048, %d, %d); if (gl(c, r, 808) == 0) { fehler := fehler + 1; } free(x, 3072); free(y, 3072); free(c, 1024); free(r, 1024); }\n"
                        % (w, w, w, w, k, nn, von, ref, nn, von))
    # Ueberlappung: Ziel c liegt auf a, a+1, d, b+1, d+1
    for ziel in (0, w, 2048, 1024 + w, 2048 + w):
        main.append("  { var x: int64 := neu(%d); var y: int64 := neu(%d); %s(x, x+1024, x+%d, x+2048, 40, 0); %s(y, y+1024, y+%d, y+2048, 40, 0); if (gl(x, y, 3072) == 0) { fehler := fehler + 1; } }\n"
                    % (w, w, k, ziel, ref, ziel))
# Reduktion: kleine ganze Zahlen, Umordnung ist exakt
for n, w in reds:
    for nn in (0, 1, 3, 4, 5, 8, 9, 100):
        po = "pokef64" if w == 8 else "poke32f"
        main.append("""  {
    var a: int64 := alloc(1024); var b: int64 := alloc(1024); var i: int64 := 0;
    while (i < 101) { %s(a + i*%d, ((i %% 17) - 8) as f64); %s(b + i*%d, (i %% 5) as f64); i := i + 1; }
    if (bits(%s(a, b, %d, 2.5)) != bits(%s_r(a, b, %d, 2.5))) { fehler := fehler + 1; }
    if (bits(%s_o(a, b, %d, 2.5)) != bits(%s_r(a, b, %d, 2.5))) { fehler := fehler + 1; }
    if (bits(%s(a, b, %d, 0.0 - 0.0)) != bits(%s_r(a, b, %d, 0.0 - 0.0))) { fehler := fehler + 1; }
  }
""" % (po, w, po, w, n, nn, n, nn, n, nn, n, nn, n, nn, n, nn))
main.append('  PrintStr("fehler="c); PrintInt(fehler); PrintStr("\\n"c);\n  return 0;\n}\n')
open(sys.argv[1], "w").write("import std.alloc;\n" + "".join(body) + "".join(main))
PY

: fp.gueltig fp.grenz fp.ausfuehrung   # Werte, Rest, Startindex, Ueberlappung
for c in baseline avx2,fma; do
  [ "$c" != baseline ] && [ $HWFMA = 0 ] && continue
  if baue "$TMP/k.lyx" "$TMP/k" --target-cpu=$c --compile-profile="$TMP/p.json" --compile-profile-level=detailed; then
    r="$("$TMP/k")"; [ "$r" = "fehler=0" ] && ok "$c: Werte bitgleich ($r)" || bad "$c: Werte ($r)"
    for f in addd subd muld dvd addf subf mulf dvf mad_o msd_o sumd dotd sumf dotf; do
      grep -qE "\"outcome\":\"applied\",\"reason_code\":\"[A-Z_]*\",\"function\":\"$f\"" "$TMP/p.json" || bad "$c: $f nicht vektorisiert"
    done
    for f in sumd_o dotd_o sumf_o dotf_o; do
      grep -q "\"reason_code\":\"FP_REDUCTION_NOT_PERMITTED\",\"function\":\"$f\"" "$TMP/p.json" || bad "$c: $f ohne eigenen Grund"
      grep -qE "\"outcome\":\"applied\",\"reason_code\":\"[A-Z_]*\",\"function\":\"$f\"" "$TMP/p.json" && bad "$c: $f OHNE Freigabe vektorisiert"
    done
    # #4029: ohne Freigabe in f64 (zweimal gerundet waere ps), darum bitgleich und vektorisiert.
    grep -qE "\"outcome\":\"applied\",\"reason_code\":\"[A-Z_]*\",\"function\":\"maf_o\"" "$TMP/p.json" && ok "$c: f32 a*b+c ohne Freigabe in f64 vektorisiert" || bad "$c: maf_o nicht vektorisiert"
    ok "$c: Vektorisierung je Form geprueft"
  else bad "$c: Uebersetzung"; head "$TMP/log"; fi
done

# Befehle am Erzeugnis: je ein kleines Programm
prog() { # $1 Datei $2 Annotation $3 Rumpf
  cat > "$1" <<EOS
import std.alloc;
$2
fn k(a: int64, b: int64, c: int64, d: int64, n: int64): f64 {
  var s: f64 := 0.0;
  var i: int64 := 0;
  while (i < n) { $3 i := i + 1; }
  return s;
}
fn main(): int64 { var p: int64 := alloc(512); return k(p, p, p + 256, p, 4) as int64; }
EOS
}
MA='pokef64(c + i*8, peekf64(a + i*8) * peekf64(b + i*8) + peekf64(d + i*8));'
SUM='s := s + peekf64(a + i*8);'
prog "$TMP/s1.lyx" "@fp_reassoc(true)" "$SUM"; prog "$TMP/s0.lyx" "" "$SUM"; prog "$TMP/sc.lyx" "@fp_contract(true)" "$SUM"
baue "$TMP/s1.lyx" "$TMP/s1" && baue "$TMP/s0.lyx" "$TMP/s0" && baue "$TMP/sc.lyx" "$TMP/sc" || bad "Uebersetzung Summe"
[ "$(zahl "$TMP/s1" addpd)" -ge 1 ] && ok "@fp_reassoc: addpd im Rumpf" || bad "@fp_reassoc ohne addpd"
[ "$(zahl "$TMP/s0" addpd)" = 0 ] && ok "ohne Freigabe kein addpd" || bad "addpd ohne Freigabe"
[ "$(zahl "$TMP/sc" addpd)" = 0 ] && ok "@fp_contract allein ordnet nicht um" || bad "@fp_contract ordnet um"
prog "$TMP/m1.lyx" "@fp_contract(true)" "$MA"; prog "$TMP/m0.lyx" "" "$MA"; prog "$TMP/mr.lyx" "@fp_reassoc(true)" "$MA"
baue "$TMP/m1.lyx" "$TMP/m1" --target-cpu=avx2,fma && baue "$TMP/m0.lyx" "$TMP/m0" --target-cpu=avx2,fma \
  && baue "$TMP/mr.lyx" "$TMP/mr" --target-cpu=avx2,fma && baue "$TMP/m1.lyx" "$TMP/m1n" --target-cpu=avx2 || bad "Uebersetzung FMA"
[ "$(zahl "$TMP/m1" 'vfmadd[0-9]+pd')" = 1 ] && ok "Freigabe + fma: vfmadd" || bad "vfmadd fehlt"
[ "$(zahl "$TMP/m0" 'vfmadd[0-9]+pd')" = 0 ] && [ "$(zahl "$TMP/m0" mulpd)" -ge 1 ] && [ "$(zahl "$TMP/m0" addpd)" -ge 1 ] \
  && ok "ohne Freigabe mulpd+addpd, kein vfmadd (auch mit fma-Zusage)" || bad "ohne Freigabe falsch"
[ "$(zahl "$TMP/mr" 'vfmadd[0-9]+pd')" = 0 ] && ok "@fp_reassoc allein verschmilzt nicht" || bad "@fp_reassoc verschmilzt"
[ "$(zahl "$TMP/m1n" 'vfmadd[0-9]+pd')" = 0 ] && [ "$(zahl "$TMP/m1n" mulpd)" -ge 1 ] && ok "avx2 ohne fma: kein vfmadd" || bad "avx2 erzwingt vfmadd"

# Zahlen
cat > "$TMP/z.lyx" <<'EOS'
import std.alloc;
import std.sum;
import std.fma;
fn bits(x: f64): int64 { var p: int64 := alloc(8); pokef64(p, x); return peek64(p); }
@fp_reassoc(true)
fn vek(a: int64, n: int64): f64 { var s: f64 := 0.0; var i: int64 := 0; while (i < n) { s := s + peekf64(a + i*8); i := i + 1; } return s; }
fn skal(a: int64, n: int64): f64 { var s: f64 := 0.0; var i: int64 := 0; while (i < n) { s := s + peekf64(a + i*8); i := i + 1; } return s; }
@fp_contract(true)
fn ver(a: int64, b: int64, c: int64, d: int64, n: int64) { var i: int64 := 0; while (i < n) { pokef64(c + i*8, peekf64(a + i*8) * peekf64(b + i*8) + peekf64(d + i*8)); i := i + 1; } }
fn get(a: int64, b: int64, c: int64, d: int64, n: int64) { var i: int64 := 0; while (i < n) { pokef64(c + i*8, peekf64(a + i*8) * peekf64(b + i*8) + peekf64(d + i*8)); i := i + 1; } }
@fp_contract(true)
fn ver32(a: int64, b: int64, c: int64, d: int64, n: int64) { var i: int64 := 0; while (i < n) { poke32f(c + i*4, peek32f(a + i*4) * peek32f(b + i*4) + peek32f(d + i*4)); i := i + 1; } }
fn main(): int64 {
  var a: int64 := alloc(512); var b: int64 := alloc(512); var c: int64 := alloc(512); var d: int64 := alloc(512); var e: int64 := alloc(512);
  pokef64(a, 10000000000000000.0);
  var i: int64 := 1; while (i < 33) { pokef64(a + i*8, 1.0); i := i + 1; }
  PrintStr("vek="c); PrintInt(vek(a, 33) as int64); PrintStr(" skalar="c); PrintInt(skal(a, 33) as int64);
  PrintStr(" kahan="c); PrintInt(SumKahan(a, 33) as int64); PrintStr("\n"c);
  var eps: f64 := 1.0 / 1073741824.0;
  i := 0; while (i < 8) { pokef64(a + i*8, 1.0 + eps); pokef64(b + i*8, 1.0 - eps); pokef64(d + i*8, 0.0 - 1.0); i := i + 1; }
  ver(a, b, c, d, 8); get(a, b, e, d, 8);
  PrintStr("ver="c); PrintInt(bits(peekf64(c + 56))); PrintStr(" get="c); PrintInt(bits(peekf64(e + 56)));
  PrintStr(" MathFma="c); PrintInt(bits(MathFma(1.0 + eps, 1.0 - eps, 0.0 - 1.0))); PrintStr("\n"c);
  var e2: f64 := 1.0 / 4096.0;
  i := 0; while (i < 8) { poke32f(a + i*4, 1.0 + e2); poke32f(b + i*4, 1.0 - e2); poke32f(d + i*4, 0.0 - 1.0); i := i + 1; }
  ver32(a, b, c, d, 8);
  PrintStr("f32="c); PrintInt(bits(peek32f(c + 28))); PrintStr("\n"c);
  return 0;
}
EOS
if [ $HWFMA = 1 ] && baue "$TMP/z.lyx" "$TMP/z" --target-cpu=avx2,fma; then
  soll="vek=10000000000000016 skalar=10000000000000000 kahan=10000000000000032
ver=-4886405595696988160 get=0 MathFma=-4886405595696988160
f32=-4724276009111650304"
  ist="$("$TMP/z")"; [ "$ist" = "$soll" ] && ok "Zahlen: Umordnung und Verschmelzung sichtbar, ver = MathFma" || bad "Zahlen: $ist"
  [ "$(zahl "$TMP/z" 'vfmadd[0-9]+ps')" = 1 ] && ok "f32 mit Freigabe: vfmadd..ps" || bad "vfmadd..ps fehlt"
fi

: fma.cpu   # die Zusage auch ueber @cpu(avx2, fma)
prog "$TMP/mc.lyx" "@cpu(avx2, fma)
@fp_contract(true)" "$MA"
baue "$TMP/mc.lyx" "$TMP/mc" && [ "$(zahl "$TMP/mc" 'vfmadd[0-9]+pd')" = 1 ] && ok "@cpu(avx2, fma): vfmadd" || bad "@cpu(avx2, fma)"

# Abweisungen
: fp.ungueltig fp.diagnose
weist() { # $1 Quelle $2 Muster
  printf '%s\n' "$1" > "$TMP/w.lyx"
  if baue "$TMP/w.lyx" "$TMP/w"; then bad "angenommen: $1"; else grep -q "$2" "$TMP/log" && ok "weist ab: $2" || { bad "falsche Meldung fuer: $1"; head -3 "$TMP/log"; }; fi
}
weist '@fp_reassoc(true);
fn main(): int64 { return 0; }' "ohne ';'"
weist '@fp_contract(1)
fn main(): int64 { return 0; }' "erwartet (true) oder (false)"
weist '@fp_reassoc(true)
type S = struct { x: int64; };
fn main(): int64 { return 0; }' "fp_reassoc"
weist 'fn main(): int64 { @fp_reassoc(true); return 0; }' "fp_reassoc"

# Andere Ziele: die Erlaubnis bleibt ungenutzt, die Werte strikt
for paar in arm64:aarch64 riscv64:riscv64; do
  z=${paar%:*}; q=qemu-${paar#*:}
  command -v $q >/dev/null || continue
  if baue "$TMP/z.lyx" "$TMP/z_$z" --target=$z; then
    soll="vek=10000000000000000 skalar=10000000000000000 kahan=10000000000000032"
    ist="$($q "$TMP/z_$z" | head -1)"; [ "$ist" = "$soll" ] && ok "$z: strikt" || bad "$z: $ist"
  else bad "$z: Uebersetzung"; head -3 "$TMP/log"; fi
done

echo "fp_vektor_2894_2895: $PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
