#!/usr/bin/env bash
# tests/int64_32bit_4026_test.sh — int64 auf arm-cm4 und xtensa ist ein echtes
# 64-Bit-Wort (#4026). Die Sollwerte rechnet Python unbegrenzt genau; dasselbe
# Programm laeuft auf x86-64, arm-cm4 (qemu-system-arm) und xtensa
# (qemu-xtensa). Gemeldet wird die Nummer des ersten falschen Falls, 0 = alle
# richtig. Vor dem Fix uebersetzte es auf beiden Zielen nicht ("passt nicht in
# 32 Bit").

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
. "$(dirname "$0")/lib/qemu.sh"

python3 - "$TMP/faelle.lyx" <<'PY'
import random, sys
M = 2**64
MIN = -2**63
def s(v): v &= M-1; return v - M if v >= 2**63 else v
def u(v): return v & (M-1)
def lit(v):
    if v == MIN: return "(0 - 9223372036854775807 - 1)"
    return str(v) if v >= 0 else "(0 - %d)" % -v
def tdiv(a,b):
    q = abs(a)//abs(b)
    return s(q if (a<0) == (b<0) else -q)
def rotl(x,n): n &= 63; return s((u(x)<<n) | (u(x)>>(64-n))) if n else x
def rot32(x,n):
    n &= 31; w = x & 0xFFFFFFFF
    return ((w<<n) | (w>>(32-n))) & 0xFFFFFFFF
r = random.Random(4026)
ecken = [0, 1, -1, 2, 7, 2**31-1, -2**31, 2**31, 2**32-1, 2**32, -2**32, 2**32+5,
         2**63-1, MIN, 0x123456789ABCDEF0, -0x0FEDCBA987654321]
paare = [(a, b) for a in ecken[:8] for b in ecken[6:]]
paare += [(r.choice(ecken), r.choice(ecken)) for _ in range(30)]
paare += [(s(r.getrandbits(64)), s(r.getrandbits(64))) for _ in range(30)]
paare += [(s(r.getrandbits(64)), s(r.getrandbits(r.randint(1,40)))) for _ in range(30)]
paare += [(s(r.getrandbits(64)), ) * 2 for _ in range(4)]
binaer = {
  "add": ("a + b", lambda a,b: s(a+b)),
  "sub": ("a - b", lambda a,b: s(a-b)),
  "mul": ("a * b", lambda a,b: s(a*b)),
  "div": ("a / b", tdiv),
  "mod": ("a % b", lambda a,b: s(a - b*tdiv(a,b))),
  "und": ("a & b", lambda a,b: s(u(a)&u(b))),
  "oder": ("a | b", lambda a,b: s(u(a)|u(b))),
  "xor": ("a ^ b", lambda a,b: s(u(a)^u(b))),
  "cmp": (None, lambda a,b: (a==b) + 2*(a!=b) + 4*(a<b) + 8*(a<=b) + 16*(a>b) + 32*(a>=b)),
  "ucmp": (None, lambda a,b: (u(a)<u(b)) + 2*(u(a)<=u(b)) + 4*(u(a)>u(b)) + 8*(u(a)>=u(b))),
}
weiten = [0,1,4,31,32,33,47,63]
einstellig = {
  "neg": ("0 - a", lambda a: s(-a)),
  "nicht": ("~a", lambda a: s(~a)),
  "pop": ("popcount(a)", lambda a: bin(u(a)).count("1")),
  "clz": ("clz(a)", lambda a: 64 - u(a).bit_length()),
  "ctz": ("ctz(a)", lambda a: (u(a) & -u(a)).bit_length() - 1 if a else 64),
  "bsw": ("bswap64(a)", lambda a: s(int.from_bytes(u(a).to_bytes(8,"little"),"big"))),
}
schieben = {
  "shl": ("a << n", lambda a,n: s(a << n)),
  "sar": ("a >> n", lambda a,n: a >> n),
  "rl":  ("rotl(a, n)", rotl),
  "rr":  ("rotr(a, n)", lambda a,n: rotl(a, 64-n)),
  "rl32": ("rotl32(a, n)", rot32),
  "rr32": ("rotr32(a, n)", lambda a,n: rot32(a, 32-(n&31))),
}
out = ["unit main;"]
for name,(ausdr,_) in binaer.items():
    if name == "cmp":
        out.append("""fn f_cmp(a: int64, b: int64): int64 {
  var r: int64 := 0;
  if (a == b) { r := r + 1; } if (a != b) { r := r + 2; }
  if (a < b) { r := r + 4; } if (a <= b) { r := r + 8; }
  if (a > b) { r := r + 16; } if (a >= b) { r := r + 32; }
  return r;
}""")
    elif name == "ucmp":
        out.append("""fn f_ucmp(x: int64, y: int64): int64 {
  var a: uint64 := x as uint64; var b: uint64 := y as uint64;
  var r: int64 := 0;
  if (a < b) { r := r + 1; } if (a <= b) { r := r + 2; }
  if (a > b) { r := r + 4; } if (a >= b) { r := r + 8; }
  return r;
}""")
    else:
        out.append("fn f_%s(a: int64, b: int64): int64 { return %s; }" % (name, ausdr))
for name,(ausdr,_) in einstellig.items():
    out.append("fn f_%s(a: int64): int64 { return %s; }" % (name, ausdr))
for name,(ausdr,_) in schieben.items():
    out.append("fn f_%s(a: int64, n: int64): int64 { return %s; }" % (name, ausdr))
# Acht Argumente, Rekursion, Global mit 64-Bit-Anfangswert, Speicher.
out.append("var g_w: int64 := 81985529216486895;")
out.append("""fn acht(a: int64, b: int64, c: int64, d: int64, e: int64, f: int64, g: int64, h: int64): int64 {
  return a + 2*b + 3*c + 4*d + 5*e + 6*f + 7*g + 8*h;
}
fn fak(n: int64): int64 { if (n <= 1) { return 1; } return n * fak(n - 1); }
fn summe(n: int64): int64 { var s: int64 := 0; var i: int64 := 0; while (i < n) { s := s + 3000000000 * i; i := i + 1; } return s; }
fn global_(): int64 { g_w := g_w + 4294967296; return g_w; }
fn speicher(x: int64): int64 {
  var v: int64 := 0;
  var p: int64 := (@v) as int64;
  poke64(p, x);
  if (peek64(p) != x) { return 1; }
  if (v != x) { return 2; }
  if (peek32(p) != f_sar(f_shl(x, 32), 32)) { return 3; }
  if (peek16(p) != (x & 65535)) { return 4; }
  if (peek8(p + 7) != ((x >> 56) & 255)) { return 5; }
  poke32(p + 4, 0);
  if (v != (x & 4294967295)) { return 6; }
  poke16(p, 0); poke8(p + 2, 0);
  if (v != (x & 4278190080)) { return 7; }
  return 0;
}""")
faelle = []
for name,(ausdr,f) in binaer.items():
    liste = paare if name not in ("div","mod") else [p for p in paare if p[1] != 0 and not (p[0]==MIN and p[1]==-1)]
    for a,b in liste:
        faelle.append("f_%s(%s, %s) != %s" % (name, lit(a), lit(b), lit(f(a,b))))
werte = ecken + [s(r.getrandbits(64)) for _ in range(8)]
for name,(ausdr,f) in einstellig.items():
    for a in werte:
        faelle.append("f_%s(%s) != %s" % (name, lit(a), lit(f(a))))
for name,(ausdr,f) in schieben.items():
    for a in [1, -1, MIN, 0x123456789ABCDEF0, -0x0FEDCBA987654321, 2**32+5]:
        for n in weiten:
            faelle.append("f_%s(%s, %d) != %s" % (name, lit(a), n, lit(f(a,n))))
faelle.append("acht(1000000000000, 2, 3, 4, 5, 6, 7, 9000000000000) != %d" % (10**12 + 4+9+16+25+36+49 + 8*9*10**12))
faelle.append("fak(20) != 2432902008176640000")
faelle.append("summe(100) != %d" % (3000000000 * 4950))
faelle.append("global_() != %d || global_() != %d" % (81985529216486895 + 2**32, 81985529216486895 + 2**33))
faelle.append("speicher(%s) != 0" % lit(-0x0FEDCBA987654321))
faelle.append("speicher(%s) != 0" % lit(0x7766554483221100))
bloecke = [faelle[i:i+12] for i in range(0, len(faelle), 12)]
for k, bl in enumerate(bloecke):
    out.append("fn p%d(): int64 {" % k)
    for j, c in enumerate(bl):
        out.append("  if (%s) { return %d; }" % (c, k*12+j+1))
    out.append("  return 0;\n}")
out.append("fn pruefe(): int64 {\n  var r: int64 := 0;")
for k in range(len(bloecke)):
    out.append("  r := p%d(); if (r != 0) { return r; }" % k)
out.append("  return 0;\n}")
open(sys.argv[1], "w").write("\n".join(out) + "\n")
# xtensa: CALL0 reicht 512 KB weit, deshalb die Faelle in drei Programmen.
kopf = out[:out.index("fn p0(): int64 {")]
for t in range(3):
    xt = list(kopf)
    nr = list(range(t, len(bloecke), 3))
    for k in nr:
        xt.append("fn p%d(): int64 {" % k)
        for j, c in enumerate(bloecke[k]):
            xt.append("  if (%s) { return %d; }" % (c, j+1))
        xt.append("  return 0;\n}")
    xt.append("fn pruefe(): int64 {")
    for k in nr:
        xt.append("  if (p%d() != 0) { return %d; }" % (k, len(xt) % 200 + 1))
    xt.append("  return 0;\n}")
    open(sys.argv[1] + ".%d" % t, "w").write("\n".join(xt) + "\n")
PY

pruefe() { # ziel, main, [datei]
  { cat "$TMP/${3:-faelle.lyx}"; printf '%s\n' "$2"; } > "$TMP/c.lyx"
  if ! (cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" $1 -o "$TMP/c.elf" >"$TMP/c.log" 2>&1); then
    echo "FAIL $1: uebersetzt nicht: $(grep -m3 -iE 'error|Opcode' "$TMP/c.log")"; return 1
  fi
}
melde() { # name, erhalten, erwartet
  if [ "$2" = "$3" ]; then echo "PASS $1"; PASS=$((PASS+1)); else echo "FAIL $1: '$2' erwartet '$3'"; FAIL=$((FAIL+1)); fi
}
cm() { timeout 60 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel "$1" 2>&1 | grep -vE '^qemu|terminating on signal' | tr -d '\r'; }
AUSGABE='fn main(): int64 { PrintInt(pruefe()); PrintLn(""c); exit(0); return 0; }'

if pruefe "" "$AUSGABE"; then melde x86-64 "$("$TMP/c.elf")" 0; else FAIL=$((FAIL+1)); fi
if pruefe "--target=arm-cm4" "$AUSGABE"; then
  if command -v qemu-system-arm >/dev/null; then melde arm-cm4 "$(cm "$TMP/c.elf")" 0
  else echo "HINWEIS: qemu-system-arm fehlt, arm-cm4 nur uebersetzt"; fi
else FAIL=$((FAIL+1)); fi
# xtensa meldet ueber den Rueckgabewert (8 Bit): 0 = alles richtig.
for t in 0 1 2; do
  if pruefe "--target=esp32" 'fn main(): int64 { return pruefe(); }' "faelle.lyx.$t"; then
    if [ -n "$QEMU_XTENSA" ]; then
      python3 "$ROOT/tests/lib/xtensa_huelle.py" "$TMP/c.elf" "$TMP/c.run" >/dev/null
      timeout 60 "$QEMU_XTENSA" "$TMP/c.run" >/dev/null 2>&1; melde "xtensa Teil $t" "$?" 0
    else echo "HINWEIS: qemu-xtensa fehlt, xtensa nur uebersetzt"; fi
  else FAIL=$((FAIL+1)); fi
done

# PrintInt ueber den ganzen Bereich.
printf '%s\n' 'fn zeig(x: int64) { PrintInt(x); PrintLn(""c); }
fn main(): int64 { zeig(0); zeig(7); zeig(0-42); zeig(4294967296); zeig(9223372036854775807); zeig(0-9223372036854775807-1); zeig(0-1000000000000000); exit(0); return 0; }' > "$TMP/pi.lyx"
soll="$(printf '0\n7\n-42\n4294967296\n9223372036854775807\n-9223372036854775808\n-1000000000000000')"
if (cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/pi.lyx" --target=arm-cm4 -o "$TMP/pi.elf" >"$TMP/c.log" 2>&1); then
  command -v qemu-system-arm >/dev/null && melde "arm-cm4 PrintInt" "$(cm "$TMP/pi.elf")" "$soll"
else echo "FAIL PrintInt uebersetzt nicht"; FAIL=$((FAIL+1)); fi

# Ein Rahmen ueber 4095 Byte (arm: SP ueber r12, ferne Slots).
python3 - "$TMP/gross.lyx" <<'PY'
import sys
n = 200
z = ["fn gross(x: int64): int64 {"]
for i in range(n): z.append("  var v%d: int64 := x + %d;" % (i, i))
z.append("  var s: int64 := 0;")
for i in range(n): z.append("  s := s + v%d;" % i)
z.append("  return s;\n}")
z.append('fn main(): int64 { PrintInt(gross(5000000000)); PrintLn(""c); exit(0); return 0; }')
open(sys.argv[1], "w").write("\n".join(z) + "\n")
PY
if (cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/gross.lyx" --target=arm-cm4 -o "$TMP/g.elf" >"$TMP/c.log" 2>&1); then
  command -v qemu-system-arm >/dev/null && melde "arm-cm4 Rahmen > 4095" "$(cm "$TMP/g.elf")" "$((200*5000000000 + 200*199/2))"
else echo "FAIL grosser Rahmen: $(grep -m2 -i error "$TMP/c.log")"; FAIL=$((FAIL+1)); fi

# Umwandlungen nach/von f64 rechnet keines der beiden Ziele: laut statt
# Bitmuster als Zahl.
printf 'fn f(x: f64): int64 { return x as int64; }\nfn main(): int64 { return f(2.5); }\n' > "$TMP/l.lyx"
for z in arm-cm4 esp32; do
  out="$(cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/l.lyx" --target=$z -o "$TMP/l.elf" 2>&1)"; rc=$?
  if [ $rc -ne 0 ] && echo "$out" | grep -q '#4026'; then melde "$z f64 as int64 abgewiesen" 0 0; else melde "$z f64 as int64 abgewiesen" "rc=$rc" 0; fi
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
