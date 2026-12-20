#!/usr/bin/env bash
# tests/f2i_schmal_3565_test.sh — #3565: f64/f32 -> Ganzzahl saettigt auf den ZIELTYP.
#
# Wirkung am Erzeugnis, nicht nur "Wert liegt im Bereich": fuer jede Ganzzahlbreite
# (int8 uint8 int16 uint16 int32 uint32 int64 uint64) und jede Quellart (f64 und f32)
# wird eine Reihe Grenzwerte gewandelt -- knapp ueber/unter hi/lo, 2^31, 2^32, 2^63,
# 2^64, +-Inf, NaN, -0.0 -- und die Ausgabe gegen ein Referenzmodell gehalten, das
# in Python gerechnet wird (nicht vom Compiler). Geprueft wird die Laufzeitwandlung
# (Variable) und die Konstantenfaltung (`con K := x as T`) getrennt, je auf
# x86-64 nativ, arm64 und riscv64 unter qemu, wasm32 unter node; lyxos (#3800) nur
# Laufzeitwandlung, ausgefuehrt ueber den LBF-Lader unter Linux (nicht auf dem Geraet).
#
# Vorher (Stand 80ab91f6c): der 64-Bit-Wert wurde gesaettigt und DANACH auf die
# Breite gekuerzt (`1e36 as int8` ergab -1 statt 127), uint64 saettigte auf 2^63-1
# statt auf 2^64-1. Der Test muss dafuer rot sein.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -f "$TMP"/* 2>/dev/null; rmdir "$TMP" 2>/dev/null' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if ! command -v python3 >/dev/null 2>&1; then echo "FAIL python3 fehlt -- Referenzmodell nicht rechenbar, NICHT gemessen"; exit 1; fi
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt — NICHT gemessen"; exit 1; fi
NODE="$(command -v node || command -v nodejs)"
if [ -z "$NODE" ]; then echo "FAIL node fehlt -- wasm32 nicht gemessen"; exit 1; fi

# Referenzmodell und Quelltexte: ein Python-Lauf erzeugt alles. Die Erwartung kommt
# aus der Definition (Sattigung auf [lo,hi] des Zieltyps, NaN -> 0, Trunkierung),
# nicht aus einer Ausgabe des Compilers.
cat > "$TMP/gen.py" <<'PY'
import math, struct, sys
out = sys.argv[1]
TYPES = [("int8", -2**7, 2**7-1), ("uint8", 0, 2**8-1), ("int16", -2**15, 2**15-1),
         ("uint16", 0, 2**16-1), ("int32", -2**31, 2**31-1), ("uint32", 0, 2**32-1),
         ("int64", -2**63, 2**63-1), ("uint64", 0, 2**64-1)]
def conv(x, lo, hi, u64):
    if math.isnan(x): return 0
    if x >= hi + 1: v = hi
    elif x <= lo - 1: v = lo
    else: v = int(x)
    if u64 and v >= 2**63: v -= 2**64     # PrintInt druckt vorzeichenbehaftet
    return v
def f32(x): return struct.unpack('f', struct.pack('f', x))[0]
# (Lyx-Ausdruck, Python-Wert). Die Python-Auswertung ist IEEE-754 wie der Lyx-Ausdruck.
# NaN/-0.0/Inf brauchen Laufzeitwerte (siehe ZEILEN_LAUF); in der Faltung fehlen sie.
LIT = [
 ("0.0", "0.0"), ("0.0 - 0.5", "0.0 - 0.5"), ("0.5", "0.5"),
 ("127.5", "127.5"), ("127.0", "127.0"), ("128.0", "128.0"), ("0.0 - 128.0", "0.0 - 128.0"),
 ("0.0 - 128.5", "0.0 - 128.5"), ("0.0 - 129.0", "0.0 - 129.0"),
 ("255.0", "255.0"), ("256.0", "256.0"), ("0.0 - 1.0", "0.0 - 1.0"),
 ("32767.0", "32767.0"), ("32768.0", "32768.0"), ("0.0 - 32768.0", "0.0 - 32768.0"), ("0.0 - 32769.0", "0.0 - 32769.0"),
 ("65535.0", "65535.0"), ("65536.0", "65536.0"),
 ("2147483647.0", "2147483647.0"), ("2147483648.0", "2147483648.0"),
 ("0.0 - 2147483648.0", "0.0 - 2147483648.0"), ("0.0 - 2147483649.0", "0.0 - 2147483649.0"),
 ("4294967295.0", "4294967295.0"), ("4294967296.0", "4294967296.0"),
 ("9223372036854774784.0", "9223372036854774784.0"), ("9223372036854775808.0", "9223372036854775808.0"),
 ("0.0 - 9223372036854775808.0", "0.0 - 9223372036854775808.0"), ("0.0 - 9223372036854777856.0", "0.0 - 9223372036854777856.0"),
 ("10000000000000000000.0", "10000000000000000000.0"), ("13835058055282163712.0", "13835058055282163712.0"),
 ("18446744073709549568.0", "18446744073709549568.0"), ("18446744073709551616.0", "18446744073709551616.0"),
 ("1000000000000000000000000000000000000.0", "1000000000000000000000000000000000000.0"),
 ("0.0 - 1000000000000000000000000000000000000.0", "0.0 - 1000000000000000000000000000000000000.0"),
]
# Laufzeit-Sonderwerte: Lyx-Variable, Python-Wert
SPEZIAL = [("vnan", float("nan")), ("vinf", float("inf")), ("vninf", float("-inf")), ("vnzero", -0.0)]

# f32-Spalten nur fuer Werte, die als f32 EXAKT sind: der Test misst die Saettigung,
# das Runden von `as f32` misst tests/f32_rundung_3786_test.sh (#3786).
def exakt32(x):
    return math.isnan(x) or math.isinf(x) or f32(x) == x

def rowvals(x):
    cols = [conv(x, lo, hi, n == "uint64") for n, lo, hi in TYPES]
    if exakt32(x):
        g = f32(x)
        cols += [conv(g, lo, hi, n == "uint64") for n, lo, hi in TYPES]
    return cols

# --- Laufzeitprogramm: jede Zeile = eine Eingabe; 8 f64-Spalten, dann (nur bei exakten
# f32-Werten, Flag 1) 8 f32-Spalten. Die Zeile endet mit einem Zeilenumbruch.
L = ["unit main;"]
for i, (n, lo, hi) in enumerate(TYPES):
    L.append(f"fn c{i}(f: f64): {n} {{ return f as {n}; }}")
    L.append(f"fn g{i}(f: f32): {n} {{ return f as {n}; }}")
L.append("fn row(f: f64, w: int64): int64 {")
for i in range(8):
    L.append(f'    PrintInt(c{i}(f)); PrintStr(" ");' if i < 7 else f'    PrintInt(c{i}(f));')
L.append("    if (w != 0) {")
L.append("        var g: f32 := f as f32;")
for i in range(8):
    L.append(f'        PrintStr(" "); PrintInt(g{i}(g));')
L.append("    }")
L.append('    PrintStr("\\n");')
L.append("    return 0;\n}")
L.append("fn main(): int64 {")
L.append("    var z: f64 := 0.0;")
L.append("    var vnan: f64 := z / z;")
L.append("    var vinf: f64 := 1.0 / z;")
L.append("    var vninf: f64 := 0.0 - 1.0 / z;")
L.append("    var vnzero: f64 := (0.0 - 0.0) * (0.0 - 1.0);")
lauf_expect = []
for nm, py in SPEZIAL:
    w = 1 if exakt32(py) else 0
    L.append(f"    row({nm}, {w});")
    lauf_expect.append(" ".join(str(v) for v in rowvals(py)))
for lx, py in LIT:
    w = 1 if exakt32(eval(py)) else 0
    L.append(f"    row({lx}, {w});")
    lauf_expect.append(" ".join(str(v) for v in rowvals(eval(py))))
L.append("    return 0;\n}")
open(f"{out}/laufz.lyx", "w").write("\n".join(L) + "\n")
open(f"{out}/laufz.want", "w").write("\n".join(lauf_expect) + "\n")

# --- Konstantenprogramm: je Literal ein `con` je Breite (f64-Quelle, ohne NaN/-0.0)
K = ["unit main;"]
konst_expect = []
for j, (lx, py) in enumerate(LIT):
    for i, (n, lo, hi) in enumerate(TYPES):
        K.append(f"con K{j}_{i}: {n} := ({lx}) as {n};")
    konst_expect.append(" ".join(str(conv(eval(py), lo, hi, n == "uint64")) for n, lo, hi in TYPES))
K.append("fn main(): int64 {")
for j in range(len(LIT)):
    K.append("    " + " PrintStr(\" \"); ".join(f"PrintInt(K{j}_{i});" for i in range(8)) + ' PrintStr("\\n");')
K.append("    return 0;\n}")
open(f"{out}/konst.lyx", "w").write("\n".join(K) + "\n")
open(f"{out}/konst.want", "w").write("\n".join(konst_expect) + "\n")

# --- lyxos (#3800): nicht druckend, sondern selbstpruefend. main gibt 77 zurueck, wenn
# alle Werte dem Modell entsprechen, sonst die Zeilennummer (1..) der ersten Abweichung.
# Ausgefuehrt ueber den lokalen LBF-Lader (nur Ganzzahl-Rueckgabe, kein Allokieren).
def lit(v): return str(v) if v > -2**63 else "(0 - 9223372036854775807 - 1)"
X = L[:L.index("fn row(f: f64, w: int64): int64 {")]
rows = [(nm, py) for nm, py in SPEZIAL] + [(lx, eval(py)) for lx, py in LIT]
for k, (_, py) in enumerate(rows):
    X.append(f"fn r{k}(f: f64): int64 {{")
    for i, v in enumerate(rowvals(py)[:8]):
        X.append(f"    if (c{i}(f) != {lit(v)}) {{ return {k+1}; }}")
    if exakt32(py):
        X.append("    var g: f32 := f as f32;")
        for i, v in enumerate(rowvals(py)[8:]):
            X.append(f"    if (g{i}(g) != {lit(v)}) {{ return {k+1}; }}")
    X.append("    return 0;\n}")
X += [s for s in L[L.index("fn main(): int64 {"):] if s.startswith(("fn main", "    var "))]
X.append("    var e: int64 := 0;")
for k, (lx, _) in enumerate(rows):
    X.append(f"    e := r{k}({lx}); if (e != 0) {{ return e; }}")
X.append("    return 77;\n}")
open(f"{out}/lyxos.lyx", "w").write("\n".join(X) + "\n")
PY
python3 "$TMP/gen.py" "$TMP" || { echo "FAIL Referenzmodell nicht erzeugt"; exit 1; }

# wasm32-Laeufer: schreibt die print-Ausgabe nach stdout und meldet den Rueckgabewert
cat > "$TMP/wirt.mjs" <<'E1'
import fs from 'fs';
const [file, fn] = process.argv.slice(2);
let mem; const dec = new TextDecoder();
const env = { write:(fd,p,l)=>{process.stdout.write(dec.decode(new Uint8Array(mem.buffer,p,l)));}, random:(p,l)=>l, exit:(c)=>{process.exit(c);} };
const inst = new WebAssembly.Instance(new WebAssembly.Module(fs.readFileSync(file)), {env});
mem = inst.exports.memory;
try { const r = inst.exports[fn](); console.log("[ergebnis " + r + "]"); }
catch (e) { console.log(e instanceof WebAssembly.RuntimeError ? "[TRAP]" : "[anderer Fehler " + e + "]"); }
E1

for z in x86_64 arm64 riscv64 wasm32; do
  flag=""; emu=""
  [ $z = arm64 ] && { flag="--target=arm64"; emu="$QEMU_ARM64"; }
  [ $z = riscv64 ] && { flag="--target=riscv64"; emu="$QEMU_RISCV64"; }
  [ $z = wasm32 ] && flag="--target=wasm32"
  for f in laufz konst; do
    if ! ( cd "$ROOT" && "$LYXC" $flag "$TMP/$f.lyx" --std-path="$ROOT" -o "$TMP/$f.$z" ) >"$TMP/$f.$z.log" 2>&1; then
      nok "$z $f uebersetzt nicht: $(head -1 "$TMP/$f.$z.log")"; continue; fi
    if [ $z = wasm32 ]; then
      "$NODE" "$TMP/wirt.mjs" "$TMP/$f.$z" main >"$TMP/$f.$z.out" 2>&1 || true
      sed '$d' "$TMP/$f.$z.out" > "$TMP/$f.$z.txt"        # letzte Zeile = [ergebnis ...]
    else
      if [ -n "$emu" ]; then $emu "$TMP/$f.$z" > "$TMP/$f.$z.txt" 2>&1; else "$TMP/$f.$z" > "$TMP/$f.$z.txt" 2>&1; fi
    fi
    rc=$?
    if [ "$rc" != 0 ]; then nok "$z $f rc=$rc"; continue; fi
    if diff -q "$TMP/$f.want" "$TMP/$f.$z.txt" >/dev/null; then
      ok "$z $f ($(wc -l < "$TMP/$f.want") Zeilen, je 8 bzw. 16 Breiten)"
    else
      nok "$z $f: Ausgabe weicht ab"; diff "$TMP/$f.want" "$TMP/$f.$z.txt" | head -12
    fi
  done
done

# lyxos (#3800): Erzeugnis ueber den lokalen LBF-Lader ausfuehren.
printf 'import src.tools.lbf.loader;\nfn main(): int64 { lbf_run("%s/lyxos.lbf"c); return 111; }' "$TMP" > "$TMP/run.lyx"
if ! ( cd "$ROOT" && "$LYXC" --target=lyxos "$TMP/lyxos.lyx" --std-path="$ROOT" -o "$TMP/lyxos.lbf" ) >"$TMP/lyxos.log" 2>&1; then
  nok "lyxos uebersetzt nicht: $(grep -m1 -i error "$TMP/lyxos.log")"
elif ! ( cd "$ROOT" && "$LYXC" "$TMP/run.lyx" --std-path="$ROOT" -I "$ROOT" -o "$TMP/run" ) >"$TMP/run.log" 2>&1; then
  nok "lyxos Lader uebersetzt nicht: $(grep -m1 -i error "$TMP/run.log")"
else
  "$TMP/run" >/dev/null 2>&1; rc=$?
  if [ "$rc" = 77 ]; then ok "lyxos laufz (ausgefuehrt ueber LBF-Lader)"; else nok "lyxos laufz: rc=$rc statt 77 (rc<77: erste abweichende Zeile)"; fi
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
