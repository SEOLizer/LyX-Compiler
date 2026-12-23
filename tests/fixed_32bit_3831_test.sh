#!/usr/bin/env bash
# tests/fixed_32bit_3831_test.sh — std.fixed auf Zielen, die int64 als 32-Bit-Wort
# halten (#3831). Sollwerte rechnet Python unbegrenzt genau; dieselben Faelle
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

python3 - "$TMP/faelle.lyx" "$TMP/faelle_xt.lyx" <<'PY'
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
# FixToInt nutzt panic; das gibt es auf xtensa nicht (#1339), dort also ohne.
toint = []
for v, q in [(-24,4),(24,4),(MIN,16),(MAX,16),(-1,31),(MIN,31),(-98304,16)]:
    w = abs(v) >> q
    toint.append("FixToInt(%s, %d) != %s" % (lit(v), q, lit(w if v >= 0 else -w)))
def schreibe(datei, liste):
    # in Bloecken: ein Rahmen ueber 4095 Byte geht auf arm-cm nicht (#2228)
    out = ["unit main;", "import std.fixed;"]
    bloecke = [liste[i:i+16] for i in range(0, len(liste), 16)]
    for k, bl in enumerate(bloecke):
        out.append("fn p%d(): int64 {" % k)
        for j, c in enumerate(bl):
            out.append("  if (%s) { return %d; }" % (c, k*16+j+1))
        out.append("  return 0;\n}")
    out.append("fn pruefe(): int64 {\n  var r: int64 := 0;")
    for k in range(len(bloecke)):
        out.append("  r := p%d(); if (r != 0) { return r; }" % k)
    out.append("  return 0;\n}")
    open(datei, "w").write("\n".join(out) + "\n")
schreibe(sys.argv[1], faelle + toint)
schreibe(sys.argv[2], faelle)
PY

pruefe() { # ziel, main, [faelle]
  { cat "$TMP/${3:-faelle}.lyx"; printf '%s\n' "$2"; } > "$TMP/c.lyx"
  if ! (cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" $1 -o "$TMP/c.elf" >"$TMP/c.log" 2>&1); then
    echo "FAIL $1: uebersetzt nicht: $(grep -m1 -iE 'error|Opcode' "$TMP/c.log")"; return 1
  fi
}
melde() { # name, erhalten, erwartet
  if [ "$2" = "$3" ]; then echo "PASS $1"; PASS=$((PASS+1)); else echo "FAIL $1: Fall '$2' erwartet '$3'"; FAIL=$((FAIL+1)); fi
}
AUSGABE='fn main(): int64 { PrintInt(pruefe()); PrintLn(""c); exit(0); return 0; }'

if pruefe "" "$AUSGABE"; then melde x86-64 "$("$TMP/c.elf")" 0; else FAIL=$((FAIL+1)); fi

if pruefe "--target=arm-cm4" "$AUSGABE"; then
  if command -v qemu-system-arm >/dev/null; then
    got="$(timeout 20 qemu-system-arm -M olimex-stm32-h405 -nographic -semihosting -kernel "$TMP/c.elf" 2>&1 | grep -v qemu | tr -d '\r')"
    melde arm-cm4 "$got" 0
  else echo "HINWEIS: qemu-system-arm fehlt, arm-cm4 nur uebersetzt"; fi
else FAIL=$((FAIL+1)); fi

# xtensa meldet ueber den Rueckgabewert (8 Bit), deshalb nur 0 / nicht 0.
if pruefe "--target=esp32" 'fn main(): int64 { if (pruefe() != 0) { return 1; } return 0; }' faelle_xt; then
  if [ -n "$QEMU_XTENSA" ]; then
    python3 "$ROOT/tests/lib/xtensa_huelle.py" "$TMP/c.elf" "$TMP/c.run" >/dev/null
    timeout 60 "$QEMU_XTENSA" "$TMP/c.run" >/dev/null 2>&1; melde xtensa "$?" 0
  else echo "HINWEIS: qemu-xtensa fehlt, xtensa nur uebersetzt"; fi
else FAIL=$((FAIL+1)); fi

# Was 64 Bit braucht, muss dort LAUT scheitern, nicht still rechnen.
for f in 'FixMulQ(100, 100, 4)' 'FixAdd(1, 2)' 'FixSqrtQ(64, 4)'; do
  printf 'import std.fixed;\nfn main(): int64 { return %s; }\n' "$f" > "$TMP/l.lyx"
  for z in arm-cm4 esp32; do
    out="$(cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/l.lyx" --target=$z -o "$TMP/l.elf" 2>&1)"; rc=$?
    if [ $rc -ne 0 ] && echo "$out" | grep -qE '32 Bit|#1339'; then melde "$z $f abgewiesen" 0 0; else melde "$z $f abgewiesen" "rc=$rc" 0; fi
  done
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
