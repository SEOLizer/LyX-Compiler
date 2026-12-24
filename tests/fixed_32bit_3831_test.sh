#!/usr/bin/env bash
# tests/fixed_32bit_3831_test.sh — std.fixed auf den 32-Bit-Zielen (#3831, #4026:
# seit dort echtes int64, freie Skala, FixFromF64/ToF64, FixToStrIn, panic). Sollwerte rechnet Python unbegrenzt genau; dieselben Faelle
# laufen auf x86-64, arm-cm4 (qemu-system-arm) und xtensa (qemu-xtensa).
# Gemeldet wird die Nummer des ersten falschen Falls, 0 = alle richtig.
# Vor dem Fix auf arm-cm4/xtensa rot: Q31-/Q16.16-Produkt und Q31-Summe.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
. "$(dirname "$0")/lib/qemu.sh"

python3 - "$TMP/faelle.lyx" <<'PY'
import random, sys
MAX, MIN = 2**31-1, -2**31
def sat(v, lo=MIN, hi=MAX): return max(lo, min(hi, v))
def lit(v):
    if v == MIN: return "(0 - 2147483647 - 1)"
    return str(v) if v >= 0 else "(0 - %d)" % -v
ops = {
  "FixQ15Mul":      lambda a,b: sat((a*b + 2**14) >> 15, -32768, 32767),
  "FixQ31Mul":      lambda a,b: sat((a*b + 2**30) >> 31),
  "FixQ16_16Mul":   lambda a,b: sat((a*b + 2**15) >> 16),
  "FixSatAddQ31":   lambda a,b: sat(a+b),
  "FixSatSubQ31":   lambda a,b: sat(a-b),
  "FixSatAddQ16_16":lambda a,b: sat(a+b),
  "FixSatAddQ15":   lambda a,b: sat(a+b, -32768, 32767),
  "FixSatSubQ15":   lambda a,b: sat(a-b, -32768, 32767),
}
r = random.Random(3831)
rand = [(r.randint(MIN, MAX), r.randint(MIN, MAX)) for _ in range(12)]
rand += [(r.randint(-2**20, 2**20), r.randint(-2**20, 2**20)) for _ in range(8)]
ecken = [(MIN,MIN),(MAX,MAX),(MIN,MAX),(MAX,MIN),(MIN,1),(MIN,-1),(MAX,1),(-1,-1),
         (65535,65535),(-65536,65535),
         (1,32768),(-1,32768),(3,32768),(1,2**30),(-1,2**30),(3,2**30),   # Rundung auf der Haelfte
         (196608,131072),(MAX,65536),(MAX,65537),(MIN,65537),(2**23,2**24)]
faelle = []
for name, f in ops.items():
    for a, b in ecken + rand:
        if name.endswith("Q15") or name == "FixQ15Mul":
            a, b = sat(a, -32768, 32767), sat(b, -32768, 32767)
        faelle.append("%s(%s, %s) != %s" % (name, lit(a), lit(b), lit(f(a,b))))
for v, q in [(-24,4),(24,4),(MIN,16),(MAX,16),(-1,31),(MIN,31),(-98304,16)]:
    w = abs(v) >> q
    faelle.append("FixToInt(%s, %d) != %s" % (lit(v), q, lit(w if v >= 0 else -w)))

# #4026: was 64 Bit braucht. Orakel: Python (unbegrenzt genau).
import struct
from fractions import Fraction
W = 2**64
MX, MN = 2**63-1, -2**63
def l64(v): return "(0 - 9223372036854775807 - 1)" if v == MN else (str(v) if v >= 0 else "(0 - %d)" % -v)
def s64(v): return sat(v, MN, MX)
def bits(f): return struct.unpack("<q", struct.pack("<d", f))[0]
def mulq(a, b, q, rund): return s64((a*b + (2**(q-1) if rund and q else 0)) >> q)
def divq(a, b, q):
    w = ((abs(a) << q) + abs(b)//2) // abs(b)
    return s64(-w if (a < 0) != (b < 0) else w)
def fromf(x, q):
    t = Fraction(x) * 2**q
    i = t.numerator // t.denominator          # abgerundet
    if t - i >= Fraction(1,2): i += 1              # Haelfte nach +unendlich (wie bisher)
    return s64(i)
def tostr(v, q, n):
    z = (abs(v) * 10**n * 2 + 2**q) // 2**(q+1)
    d = str(z).rjust(n+1, "0")
    if n: d = d[:-n] + "." + d[-n:]
    return ("-" if v < 0 else "") + d
werte = [0,1,-1,3,-3,10,MX,MN,MN+1,2**32,2**32+1,-(2**32),2**53+1,2**53+3,-(2**53)-1,2**62,
         12345678901234567,-98765432109876543]
werte += [r.randint(MN, MX) for _ in range(6)]
qs = [0,1,4,31,32,52,62]
for k in range(36):
    a, b, q = r.choice(werte), r.choice(werte), r.choice(qs)
    faelle.append("FixMulQ(%s, %s, %d) != %s" % (l64(a), l64(b), q, l64(mulq(a,b,q,True))))
    if b: faelle.append("FixDivQ(%s, %s, %d) != %s" % (l64(a), l64(b), q, l64(divq(a,b,q))))
faelle.append("FixAdd(%s, 1) != %s" % (l64(MX), l64(MX)))
faelle.append("FixDivQ(%s, %s, 62) != %s" % (l64(MN), l64(MN), l64(2**62)))
faelle.append("FixDivQ(%s, (0 - 1), 0) != %s" % (l64(MN), l64(MX)))
faelle.append("FixSqrtQ(64, 4) != 32")
# kleine Quotienten: Bit 0 des Dividenden entscheidet (3/5 rundet auf 1)
for a in (1,2,3,4,5,7,9,11,-3,-7):
    for b in (1,2,3,5,7,-5):
        for q in (0,1):
            faelle.append("FixDivQ(%s, %s, %d) != %s" % (l64(a), l64(b), q, l64(divq(a,b,q))))
fw = [0.0,-0.0,0.5,-0.5,1.5,-1.5,2.5,-2.5,0.25,-0.75,0.49999999999999994,1e-300,-1e-300,5e-324,
      3.141592653589793,-1234567.000001,4503599627370495.5,9007199254740993.0,9.2e18,-9.3e18,
      9223372036854775807.0,-9223372036854775808.0,1e300,float("inf"),float("-inf")]
for k, x in enumerate(fw):
    for q in (0, qs[k % len(qs)], 16):
        big = x != 0 and abs(x) == float("inf")
        w = (MX if x > 0 else MN) if big else fromf(x, q)
        faelle.append("vonF(%s, %d) != %s" % (l64(bits(x)), q, l64(w)))
for v in werte:
    for q in (0, r.choice(qs), 62):
        faelle.append("zuF(%s, %d) != %s" % (l64(v), q, l64(bits(float(v) / 2.0**q))))
text = []
for v, q, n in [(0,0,0),(MN,0,0),(MN,62,5),(MX,31,12),(-1,4,0),(8,4,0),(-8,4,0),(15,4,1),
                (255,8,8),(12345678901234567,32,18),(-3,52,20),(1,62,60),(999999,10,2)]:
    text.append('!gleich(FixToStrIn(puffer(), %s, %d, %d), "%s"c)' % (l64(v), q, n, tostr(v,q,n)))
faelle += text

def schreibe(datei, liste, nr):
    # #4026: in mehreren Programmen, CALL0 (xtensa) reicht 512 KB weit.
    out = ["unit main;", "import std.fixed;"]
    out.append("".join("var b%d: int64 := 0;\n" % i for i in range(16)))
    out.append("fn puffer(): int64 { return (@b0) as int64; }")
    out.append("fn gleich(a: pchar, b: pchar): bool {\n  var i: int64 := 0;\n  while (peek8((a as int64) + i) == peek8((b as int64) + i)) {\n    if (peek8((a as int64) + i) == 0) { return true; }\n    i := i + 1;\n  }\n  return false;\n}")
    out.append("fn vonF(b: int64, q: int64): int64 { var t: int64 := b; return FixFromF64(peekf64((@t) as int64), q); }")
    out.append("fn zuF(v: int64, q: int64): int64 { var t: int64 := 0; pokef64((@t) as int64, FixToF64(v, q)); return t; }")
    bloecke = [liste[i:i+16] for i in range(0, len(liste), 16)]
    for k, bl in enumerate(bloecke):
        out.append("fn p%d(): int64 {" % k)
        for j, c in enumerate(bl):
            out.append("  if (%s) { return %d; }" % (c, nr+k*16+j+1))
        out.append("  return 0;\n}")
    out.append("fn pruefe(): int64 {\n  var r: int64 := 0;")
    for k in range(len(bloecke)):
        out.append("  r := p%d(); if (r != 0) { return r; }" % k)
    out.append("  return 0;\n}")
    open(datei, "w").write("\n".join(out) + "\n")
for t in range(3):
    schreibe(sys.argv[1] + ".%d" % t, faelle[t::3], t*1000)
PY

pruefe() { # ziel, main, [datei]
  { [ -n "$3" ] && cat "$TMP/$3"; printf '%s\n' "$2"; } > "$TMP/c.lyx"
  if ! (cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" $1 -o "$TMP/c.elf" >"$TMP/c.log" 2>&1); then
    echo "FAIL $1: uebersetzt nicht: $(grep -m1 -iE 'error|Opcode' "$TMP/c.log")"; return 1
  fi
}
melde() { # name, erhalten, erwartet
  if [ "$2" = "$3" ]; then echo "PASS $1"; PASS=$((PASS+1)); else echo "FAIL $1: Fall '$2' erwartet '$3'"; FAIL=$((FAIL+1)); fi
}
arm() { timeout 20 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel "$TMP/c.elf" 2>&1 | grep -v qemu | tr -d '\r'; }
xt() {
  python3 "$ROOT/tests/lib/xtensa_huelle.py" "$TMP/c.elf" "$TMP/c.run" >/dev/null
  timeout 60 "$QEMU_XTENSA" "$TMP/c.run" >/dev/null 2>&1
}
command -v qemu-system-arm >/dev/null || echo "HINWEIS: qemu-system-arm fehlt, arm-cm4 nur uebersetzt"
[ -n "$QEMU_XTENSA" ] || echo "HINWEIS: qemu-xtensa fehlt, xtensa nur uebersetzt"
AUSGABE='fn main(): int64 { PrintInt(pruefe()); PrintLn(""c); exit(0); return 0; }'

for t in 0 1 2; do
  d="faelle.lyx.$t"
  if pruefe "" "$AUSGABE" "$d"; then melde "x86-64 Teil $t" "$("$TMP/c.elf")" 0; else FAIL=$((FAIL+1)); fi
  if pruefe "--target=arm-cm4" "$AUSGABE" "$d"; then
    command -v qemu-system-arm >/dev/null && melde "arm-cm4 Teil $t" "$(arm)" 0
  else FAIL=$((FAIL+1)); fi
  # xtensa meldet ueber den Rueckgabewert (8 Bit), deshalb nur 0 / nicht 0.
  if pruefe "--target=esp32" 'fn main(): int64 { if (pruefe() != 0) { return 1; } return 0; }' "$d"; then
    if [ -n "$QEMU_XTENSA" ]; then xt; melde "xtensa Teil $t" "$?" 0; fi
  else FAIL=$((FAIL+1)); fi
done

# panic in std.fixed bricht auf xtensa mit ILL ab (rc 132), statt weiterzurechnen.
for f in 'FixToInt(1, 63)' 'FixDivQ(1, 0, 4)'; do
  if pruefe "--target=esp32" "import std.fixed;
fn main(): int64 { var x: int64 := $f; return 0; }"; then
    if [ -n "$QEMU_XTENSA" ]; then xt; melde "xtensa panic $f" "$?" 132; fi
  else FAIL=$((FAIL+1)); fi
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
