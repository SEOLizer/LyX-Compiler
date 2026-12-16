#!/usr/bin/env bash
# tests/nn_int8_quant_2864_test.sh -- #2864: quantisierte dichte Schicht
# (std.nn_int8.NnQuantSym + NnDenseS8) mit Software-Rueckfall auf allen Zielen.
#
# Gemessen, nicht geschaetzt:
#  1. Quantisierung: Skalen und int8-Werte stimmen BITGENAU mit einer Python-
#     Rechnung derselben Formel (s = max|x|/127, Rundung von der Null weg).
#  2. Schicht: die f64-Ausgabe ist BITGLEICH zur Python-Rechnung aus der
#     exakten int-Summe (NnDotS8) und der Skalierung in gleicher Operationsfolge.
#  3. Quantisierungsfehler: |y_q - y_f64| liegt unter der hergeleiteten Schranke
#     sum_i (|w_i| s_x/2 + |x_i| s_w/2 + s_w s_x/4) plus 1e-12 relativ (Gleit-
#     komma-Rundung). Der groesste Fehler je Fall wird ausgegeben.
#  4. Gleiche Bits auf allen Wegen: x86-64 nativ (Software), arm64 mit +dotprod
#     unter qemu (SDOT im Erzeugnis gezaehlt), arm64 ohne Zusage (Software).
#  5. I8MM-Weg (#2878): mit Zusage +i8mm und Erkennung (qemu -cpu max) laeuft
#     der SMMLA-Weg (im Erzeugnis gezaehlt), mit Zusage aber OHNE Erkennung
#     (qemu -cpu neoverse-n1, ohne FEAT_I8MM) der Rueckfall -- kein SIGILL,
#     gleiche Bits. Die Dreiwertigkeit CpuArmHasI8MM() wird gemessen: 1 unter
#     -cpu max, 0 unter neoverse-n1, -1 auf x86-64.
#
# VNNI (VPDPBUSD, x86) ist NICHT Teil dieses Tests: der Befehl ist am Host und
# unter qemu nicht ausfuehrbar. Die Gruende stehen in std/nn_int8.lyx und im Bericht.
#
# Die Eingaben kommen als exakte IEEE-Bitmuster (poke64): keine Dezimalrundung
# zwischen Python und Lyx. Erwartung ist Python, nicht der Compiler.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
. "$(dirname "$0")/lib/qemu.sh"   # #2048

python3 -I - "$TMP" <<'PY'
import math, random, struct, sys, os
T = sys.argv[1]
rnd = random.Random(2864)
def bits(v): return struct.unpack('<q', struct.pack('<d', v))[0]
def quant(xs):
    mx = max([abs(v) for v in xs] + [0.0])
    s = mx / 127.0 if mx > 0.0 else 1.0
    q = []
    for v in xs:
        r = v / s
        m = math.floor(abs(r) + 0.5)
        q.append(int(-m if r < 0.0 else m))
    return s, q
CASES = [(8, 37), (4, 1000), (3, 16), (1, 1), (2, 40)]
L = ["import std.alloc;", "import std.nn_int8;"]
exp = []
report = []
for ci, (rows, cols) in enumerate(CASES):
    W = [[rnd.uniform(-1, 1) * rnd.choice([0.05, 1.0, 3.0]) for _ in range(cols)] for _ in range(rows)]
    x = [rnd.uniform(-2, 2) for _ in range(cols)]
    b = [rnd.uniform(-1, 1) for _ in range(rows)]
    sx, qx = quant(x)
    ws, qw = [], []
    for r in range(rows):
        s, q = quant(W[r]); ws.append(s); qw.append(q)
    y = []
    for r in range(rows):
        acc = sum(qw[r][i] * qx[i] for i in range(cols))
        y.append(b[r] + ws[r] * sx * float(acc))
    # Erwartete Ausgabe in der Reihenfolge der Lyx-Ausgaben
    exp.append(str(bits(sx)))
    exp += [str(v & 255) for v in qx]
    for r in range(rows):
        exp.append(str(bits(ws[r])))
        exp += [str(v & 255) for v in qw[r]]
    exp += [str(bits(v)) for v in y]
    yf = [b[r] + sum(W[r][i] * x[i] for i in range(cols)) for r in range(rows)]
    worst = 0.0; worst_ratio = 0.0
    for r in range(rows):
        err = abs(y[r] - yf[r])
        bnd = sum(abs(W[r][i]) * sx / 2 + abs(x[i]) * ws[r] / 2 + ws[r] * sx / 4 for i in range(cols))
        bnd += 1e-12 * (abs(b[r]) + sum(abs(W[r][i] * x[i]) for i in range(cols)))
        assert err <= bnd, ("Schranke gerissen", ci, r, err, bnd)
        worst = max(worst, err); worst_ratio = max(worst_ratio, err / bnd)
    scale = max(abs(v) for v in yf)
    report.append("%d %d %.3e %.3e %.3f" % (rows, cols, worst, scale, worst_ratio))
    # Lyx-Funktion je Fall
    L += ["fn case%d(): int64 {" % ci,
          "  var x: int64 := alloc(%d);" % (8*cols),
          "  var wbuf: int64 := alloc(%d);" % (8*rows*cols),
          "  var wq: int64 := alloc(%d);" % (rows*cols),
          "  var xq: int64 := alloc(%d);" % cols,
          "  var wsc: int64 := alloc(%d);" % (8*rows),
          "  var bb: int64 := alloc(%d);" % (8*rows),
          "  var yy: int64 := alloc(%d);" % (8*rows),
          "  var sb: int64 := alloc(8);",
          "  var r: int64 := 0;"]
    L += ["  poke64(x + %d, %d);" % (8*i, bits(v)) for i, v in enumerate(x)]
    L += ["  poke64(bb + %d, %d);" % (8*i, bits(v)) for i, v in enumerate(b)]
    for r in range(rows):
        L += ["  poke64(wbuf + %d, %d);" % (8*(r*cols+i), bits(v)) for i, v in enumerate(W[r])]
    L += ["  var s: f64 = NnQuantSym(x, %d, xq);" % cols,
          "  poke64(sb, %s);" % "0", "  pokef64(sb, s);",
          "  PrintLn(peek64(sb));",
          "  r := 0; while (r < %d) { PrintLn(peek8(xq + r)); r += 1; }" % cols]
    L += ["  r := 0; while (r < %d) {" % rows,
          "    var sw: f64 = NnQuantSym(wbuf + r * %d * 8, %d, wq + r * %d);" % (cols, cols, cols),
          "    pokef64(wsc + r * 8, sw);",
          "    PrintLn(peek64(wsc + r * 8));",
          "    var c: int64 := 0;",
          "    while (c < %d) { PrintLn(peek8(wq + r * %d + c)); c += 1; }" % (cols, cols),
          "    r += 1; }"]
    L += ["  NnDenseS8(wq, wsc, %d, %d, xq, s, bb, yy);" % (rows, cols),
          "  r := 0; while (r < %d) { PrintLn(peek64(yy + r * 8)); r += 1; }" % rows,
          "  return 0;", "}"]
L += ["fn main(): int64 {"] + ["  case%d();" % i for i in range(len(CASES))] + ["  return 0;", "}"]
open(os.path.join(T, "q.lyx"), "w").write("\n".join(L) + "\n")
open(os.path.join(T, "exp.txt"), "w").write("\n".join(exp) + "\n")
open(os.path.join(T, "report.txt"), "w").write("\n".join(report) + "\n")
PY
if [ $? -ne 0 ]; then no "Python-Erwartung (Schranke oder Erzeugung)"; echo "Ergebnis: $PASS PASS, $FAIL FAIL"; exit 1; fi
ok "Python-Erwartung: Schranke je Zeile eingehalten"
build() { local n=$1; shift; ( timeout 600 "$LYXC" "$@" --std-path="$ROOT" "$TMP/q.lyx" -o "$TMP/$n" ) >"$TMP/$n.log" 2>&1; }
cnt_mm() { python3 -I -c "
import struct,sys
b=open(sys.argv[1],'rb').read(); w=[struct.unpack('<I',b[i:i+4])[0] for i in range(0,len(b)-3,4)]
print(sum((x&0xFFE0FC00)==0x4E80A400 for x in w))" "$1"; }
cnt() { python3 -I -c "
import struct,sys
b=open(sys.argv[1],'rb').read(); w=[struct.unpack('<I',b[i:i+4])[0] for i in range(0,len(b)-3,4)]
print(sum((x&0xFFE0FC00)==0x4E809400 for x in w))" "$1"; }

if build native; then
  ( ulimit -c 0; timeout 120 "$TMP/native" > "$TMP/native.out" 2>&1 ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/native.out" "$TMP/exp.txt"; then ok "x86-64 nativ (Software): Skalen, int8-Werte und Ausgabe bitgleich zu Python ($(wc -l < "$TMP/exp.txt") Zeilen)"; else no "x86-64 nativ weicht ab (rc=$rc)"; diff "$TMP/native.out" "$TMP/exp.txt" | head -4; fi
else no "x86-64 uebersetzt nicht"; sed -n 1,3p "$TMP/native.log"; fi

if [ -z "$QEMU_ARM64" ]; then no "arm64-Emulator fehlt: ohne Ausfuehrung keine Wirkung"
elif build hw --target=arm64 --target-cpu=+dotprod; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/hw" > "$TMP/hw.out" 2>&1 ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/hw.out" "$TMP/exp.txt"; then ok "arm64 +dotprod unter qemu (SDOT-Weg): bitgleich zu Python"; else no "arm64 +dotprod weicht ab (rc=$rc)"; diff "$TMP/hw.out" "$TMP/exp.txt" | head -4; fi
  s=$(cnt "$TMP/hw"); if [ "$s" -ge 1 ]; then ok "Erzeugnis mit Zusage: $s SDOT-Befehle"; else no "Erzeugnis mit Zusage ohne SDOT"; fi
else no "arm64 +dotprod uebersetzt nicht"; fi

# I8MM: Zusage +i8mm. Mit Erkennung (-cpu max) SMMLA-Weg, ohne (-cpu neoverse-n1) Rueckfall.
if build mm --target=arm64 --target-cpu=+dotprod,+i8mm; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/mm" > "$TMP/mm.out" 2>&1 ); rc=$?
  n=$(cnt_mm "$TMP/mm")
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/mm.out" "$TMP/exp.txt" && [ "$n" -ge 1 ]; then ok "I8MM-Weg (Zusage +i8mm, Erkennung -cpu max): bitgleich zu Python, SMMLA im Erzeugnis: $n"; else no "I8MM-Weg: rc=$rc, SMMLA $n"; diff "$TMP/mm.out" "$TMP/exp.txt" | head -4; fi
  ( ulimit -c 0; "$QEMU_ARM64" -cpu neoverse-n1 -L /usr/aarch64-linux-gnu "$TMP/mm" > "$TMP/mmn.out" 2>&1 ); rc=$?
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/mmn.out" "$TMP/exp.txt"; then ok "Zusage +i8mm OHNE Erkennung (neoverse-n1): Rueckfall, kein SIGILL, bitgleich zu Python"; else no "Zusage ohne Erkennung: rc=$rc"; fi
else no "arm64 +i8mm uebersetzt nicht"; fi

if build mmnz --target=arm64 --target-cpu=+dotprod; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/mmnz" > "$TMP/mmnz.out" 2>&1 ); rc=$?
  n=$(cnt_mm "$TMP/mmnz")
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/mmnz.out" "$TMP/exp.txt" && [ "$n" -eq 0 ]; then ok "ohne Zusage +i8mm: kein SMMLA im Erzeugnis, bitgleich"; else no "ohne +i8mm: rc=$rc, SMMLA $n"; fi
fi

# Dreiwertigkeit der Erkennung: 1 / 0 / -1 (nicht ermittelbar).
printf 'import std.cpu.features_arm;\nimport std.io;\nfn main(): int64 {\n  Print(CpuArmHasI8MM());\n  return 0;\n}\n' > "$TMP/det.lyx"
( cd "$ROOT" && timeout 300 "$LYXC" --target=arm64 --target-cpu=+i8mm --std-path="$ROOT" "$TMP/det.lyx" -o "$TMP/det_a" ) >/dev/null 2>&1
( cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/det.lyx" -o "$TMP/det_x" ) >/dev/null 2>&1
v1=$("$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/det_a" 2>/dev/null); v0=$("$QEMU_ARM64" -cpu neoverse-n1 -L /usr/aarch64-linux-gnu "$TMP/det_a" 2>/dev/null); vx=$("$TMP/det_x" 2>/dev/null)
if [ "$v1" = 1 ] && [ "$v0" = 0 ] && [ "$vx" = -1 ]; then ok "CpuArmHasI8MM dreiwertig: -cpu max $v1, neoverse-n1 $v0, x86-64 $vx"; else no "CpuArmHasI8MM: max=$v1 neoverse=$v0 x86=$vx"; fi

if [ -n "$QEMU_ARM64" ] && build sw --target=arm64; then
  ( ulimit -c 0; "$QEMU_ARM64" -cpu max -L /usr/aarch64-linux-gnu "$TMP/sw" > "$TMP/sw.out" 2>&1 ); rc=$?
  s=$(cnt "$TMP/sw")
  if [ "$rc" -eq 0 ] && cmp -s "$TMP/sw.out" "$TMP/exp.txt" && [ "$s" -eq 0 ]; then ok "arm64 ohne Zusage (Software): bitgleich zu Python, kein SDOT im Erzeugnis"; else no "arm64 ohne Zusage: rc=$rc, SDOT $s"; fi
fi

# Quantisierungsfehler, benannt: Schicht, Fehler und Normierung je Fall
echo "Quantisierungsfehler (Zeilen, Spalten, max|y_q-y_f|, max|y_f|, Anteil an der Schranke):"
sed 's/^/  /' "$TMP/report.txt"
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
