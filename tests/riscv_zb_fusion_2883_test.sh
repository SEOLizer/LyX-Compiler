#!/bin/bash
# #2883: Zb-Verschmelzung im riscv-Emitter (src/backend/riscv_linux.lyx, rvFuse*).
#
# Muster (IR-Paare, Zwischenglied genau einmal geschrieben und gelesen):
#   x & ~y -> ANDN (Zbb)      x | ~y -> ORN (Zbb)     ~(x ^ y) -> XNOR (Zbb)
#   x | (1<<i) -> BSET, x & ~(1<<i) -> BCLR, x ^ (1<<i) -> BINV (Zbs), je mit
#   Direktwert BSETI/BCLRI/BINVI bei konstantem i
#   (x >> i) & 1 -> BEXT, mit Direktwert BEXTI (Zbs)
#   (x & 0xFFFFFFFF) + b -> ADD.UW (Zba)
# Gemessen wird der WERT gegen Python (mit 64-Bit-Umbruch) und gegen den Lauf
# OHNE Zusage (dieselbe Lyx-Quelle, unverschmolzen). Gegenprobe: ein Zwischen-
# ergebnis, das noch ein zweites Mal gelesen wird, darf NICHT verschmolzen werden
# (am Erzeugnis gezaehlt). Befehle am Erzeugnis: Befehlsworte mit Maske gezaehlt
# (das Erzeugnis hat keine Sektionen, objdump greift nicht). LYXC MUSS der
# Compiler mit dieser Emitter-Aenderung sein (Stufe 2), nicht der Seed.
# NICHT in diesem Test: MIN/MAX (siehe folge.md).
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
if [ -z "$QEMU_RISCV64" ]; then echo "SKIP: kein qemu-riscv64"; exit 77; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ZB="+zba,+zbb,+zbs"
QCPU="rv64,zba=true,zbb=true,zbs=true"

# Quelle und Erwartung erzeugt Python (unabhaengige Rechnung mit 64-Bit-Umbruch)
python3 -I - "$T" <<'PY'
import sys
T = sys.argv[1]
M = (1 << 64) - 1
def s64(v):
    v &= M
    return v - (1 << 64) if v >> 63 else v
V = [0, 1, 2, 31, 32, 63, 64, 65, 127, 128, -1, -2, -(1 << 63), (1 << 63) - 1,
     0x0123456789ABCDEF, 0xFFFFFFFF, 0x100000000, -0x100000000, 0x80000000]
I = [0, 1, 5, 31, 32, 37, 63, 64, 65, 100, -1]
def lit(v):
    if v == -(1 << 63): return "((0 - 9223372036854775807) - 1)"
    if v < 0: return "(0 - %d)" % (-v)
    return "%d" % v
# name, Lyx-Ausdruck, Python (Schiebeweite modulo 64 wie SLL/SRL/SRA)
F2 = [
 ("andn", "x & ~y",               lambda x, y: x & ~y, V),
 ("orn",  "x | ~y",               lambda x, y: x | ~y, V),
 ("xnor", "~(x ^ y)",             lambda x, y: ~(x ^ y), V),
 ("bset", "x | (1 << y)",         lambda x, y: x | (1 << (y & 63)), I),
 ("bclr", "x & ~(1 << y)",        lambda x, y: x & ~(1 << (y & 63)), I),
 ("binv", "x ^ (1 << y)",         lambda x, y: x ^ (1 << (y & 63)), I),
 ("bext", "(x >> y) & 1",         lambda x, y: (x >> (y & 63)) & 1, I),
 ("addu", "(x & 4294967295) + y", lambda x, y: (x & 0xFFFFFFFF) + y, V),
]
out = []
funcs = []
main_calls = []
for name, expr, py, ys in F2:
    funcs.append("fn f_%s(x: int64, y: int64): int64 { return %s; }" % (name, expr))
    for x in V:
        for y in ys:
            out.append("%s %d %d %x" % (name, s64(x), y if name in ("bset","bclr","binv","bext") else s64(y), py(x, y) & M))
            main_calls.append('  showHex(f_%s(%s, %s), "%s %d %d");' % (name, lit(x), lit(y), name, s64(x), y if name in ("bset","bclr","binv","bext") else s64(y)))
# Direktwert-Fassungen (i = 37)
funcs.append("fn f_bseti(x: int64): int64 { return x | (1 << 37); }")
funcs.append("fn f_bclri(x: int64): int64 { return x & ~(1 << 37); }")
funcs.append("fn f_binvi(x: int64): int64 { return x ^ (1 << 37); }")
funcs.append("fn f_bexti(x: int64): int64 { return (x >> 37) & 1; }")
for x in V:
    out.append("bseti %d 0 %x" % (s64(x), (x | (1 << 37)) & M))
    main_calls.append('  showHex(f_bseti(%s), "bseti %d 0");' % (lit(x), s64(x)))
    out.append("bclri %d 0 %x" % (s64(x), (x & ~(1 << 37)) & M))
    main_calls.append('  showHex(f_bclri(%s), "bclri %d 0");' % (lit(x), s64(x)))
    out.append("binvi %d 0 %x" % (s64(x), (x ^ (1 << 37)) & M))
    main_calls.append('  showHex(f_binvi(%s), "binvi %d 0");' % (lit(x), s64(x)))
    out.append("bexti %d 0 %x" % (s64(x), ((x >> 37) & 1) & M))
    main_calls.append('  showHex(f_bexti(%s), "bexti %d 0");' % (lit(x), s64(x)))
# Gegenproben: Zwischenglied wird zweimal gelesen -> keine Verschmelzung
funcs.append("fn g_andn(x: int64, y: int64): int64 { var t: int64 := ~y; return (x & t) + t; }")
funcs.append("fn g_bclr(x: int64, y: int64): int64 { var u: int64 := ~(1 << y); return (x & u) + u; }")
funcs.append("fn g_bext(x: int64, y: int64): int64 { var t: int64 := x >> y; return (t & 1) + t; }")
for x in V:
    for y in V:
        t = ~y
        out.append("g_andn %d %d %x" % (s64(x), s64(y), ((x & t) + t) & M))
        main_calls.append('  showHex(g_andn(%s, %s), "g_andn %d %d");' % (lit(x), lit(y), s64(x), s64(y)))
    for y in I:
        u = ~(1 << (y & 63))
        out.append("g_bclr %d %d %x" % (s64(x), y, ((x & u) + u) & M))
        main_calls.append('  showHex(g_bclr(%s, %d), "g_bclr %d %d");' % (lit(x), y, s64(x), y))
        u = s64(x) >> (y & 63)
        out.append("g_bext %d %d %x" % (s64(x), y, ((u & 1) + u) & M))
        main_calls.append('  showHex(g_bext(%s, %d), "g_bext %d %d");' % (lit(x), y, s64(x), y))
src = "\n".join(funcs) + "\n"
src += 'fn showHex(v: int64, label: pchar): void { PrintStr(label); PrintStr(" "); var i: int64 := 0; while (i < 16) { var n: int64 := (v >> (60 - i * 4)) & 15; PrintChar(peek8(("0123456789abcdef"c as int64) + n)); i := i + 1; } PrintStr("\\n"); }\n'
src += "fn main(): int64 {\n" + "\n".join(main_calls) + "\n  return 0;\n}\n"
open(T + "/zb.lyx", "w").write(src)
open(T + "/erwartet.txt", "w").write("\n".join(out) + "\n")
# Gegenprobe-Programm: nur die drei Zwischenglieder-Muster
open(T + "/gegen.lyx", "w").write("\n".join(funcs[-3:]) + "\nfn main(): int64 { return g_andn(3, 5) + g_bclr(7, 2) + g_bext(9, 1); }\n")
PY
[ -s "$T/erwartet.txt" ] || { echo "FAIL Erwartung nicht erzeugt"; exit 1; }

ulimit -v 4000000
"$LYXC" --std-path="$REPO" --target=riscv64 "$T/zb.lyx" -o "$T/zb.ref" > "$T/l.log" 2>&1 || { echo "FAIL Referenz uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }
"$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=$ZB "$T/zb.lyx" -o "$T/zb.fz" > "$T/l.log" 2>&1 || { echo "FAIL +zb uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }
"$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=$ZB "$T/gegen.lyx" -o "$T/gegen.fz" > "$T/l.log" 2>&1 || { echo "FAIL gegen uebersetzt nicht"; exit 1; }

got_ref=$( ( ulimit -c 0; timeout 120 "$QEMU_RISCV64" -cpu rv64 "$T/zb.ref" 2>/dev/null ) )
got_fz=$( ( ulimit -c 0; timeout 120 "$QEMU_RISCV64" -cpu "$QCPU" "$T/zb.fz" 2>/dev/null ) )

# Vergleich Zeile fuer Zeile: Label (ohne letztes Feld) gleich, Wert als Zahl gleich
vgl() { python3 -I - "$1" "$T/erwartet.txt" <<'PY'
import sys
got = [l.split() for l in open(sys.argv[1]) if l.strip()]
exp = [l.split() for l in open(sys.argv[2]) if l.strip()]
bad = 0
for g, e in zip(got, exp):
    if g[:-1] != e[:-1] or int(g[-1], 16) != int(e[-1], 16):
        bad += 1
        if bad <= 3: print("  ist", " ".join(g), " soll", " ".join(e))
print(len(got), len(exp), bad)
PY
}
printf '%s\n' "$got_ref" > "$T/ref.out"
printf '%s\n' "$got_fz" > "$T/fz.out"
read -r ng ne nb < <(vgl "$T/ref.out")
if [ "$ng" = "$ne" ] && [ "$nb" = 0 ] && [ "$ne" -gt 0 ]; then pr ok "ohne Zusage (unverschmolzen) == Python: $ne Faelle"; else pr no "Referenz: $ng/$ne Zeilen, $nb abweichend"; fi
read -r ng ne nb < <(vgl "$T/fz.out")
if [ "$ng" = "$ne" ] && [ "$nb" = 0 ] && [ "$ne" -gt 0 ]; then pr ok "mit +zba,+zbb,+zbs == Python: $ne Faelle (Randwerte, i >= 64)"; else pr no "verschmolzen: $ng/$ne Zeilen, $nb abweichend"; fi

# Befehle am Erzeugnis: Befehlsworte mit Maske (Opcode + funct3 + funct7)
zaehle() { od -An -v -tx4 -w4 "$1" | tr -d ' ' | python3 -I -c '
import sys
m, v = int(sys.argv[1], 16), int(sys.argv[2], 16)
n = 0
for ln in sys.stdin:
    ln = ln.strip()
    if ln and (int(ln, 16) & m) == v: n += 1
print(n)' "$2" "$3"; }
andn_ref=$(zaehle "$T/zb.ref" 0xFE00707F 0x40007033); andn_fz=$(zaehle "$T/zb.fz" 0xFE00707F 0x40007033)
bclr_ref=$(zaehle "$T/zb.ref" 0xFE00707F 0x48001033); bclr_fz=$(zaehle "$T/zb.fz" 0xFE00707F 0x48001033)
bext_fz=$(zaehle "$T/zb.fz" 0xFE00707F 0x48005033); addu_fz=$(zaehle "$T/zb.fz" 0xFE00707F 0x0800003B)
[ "$andn_ref" = 0 ] && [ "$andn_fz" -ge 1 ] && pr ok "ANDN: ohne Zusage $andn_ref, mit Zusage $andn_fz Befehlsworte" || pr no "ANDN: ref $andn_ref fz $andn_fz"
[ "$bclr_ref" = 0 ] && [ "$bclr_fz" -ge 1 ] && pr ok "BCLR: ohne Zusage $bclr_ref, mit Zusage $bclr_fz" || pr no "BCLR: ref $bclr_ref fz $bclr_fz"
[ "$bext_fz" -ge 1 ] && pr ok "BEXT mit Zusage im Erzeugnis ($bext_fz)" || pr no "BEXT fehlt mit Zusage"
[ "$addu_fz" -ge 1 ] && pr ok "ADD.UW mit Zusage im Erzeugnis ($addu_fz)" || pr no "ADD.UW fehlt mit Zusage"

# Gegenprobe: das Zwischenergebnis steht in einer lokalen Variablen und wird
# zweimal gelesen -> keine Verschmelzung (Lesezaehler 2 bzw. Ladebefehl). am Erzeugnis
g_andn=$(zaehle "$T/gegen.fz" 0xFE00707F 0x40007033)
g_bclr=$(zaehle "$T/gegen.fz" 0xFE00707F 0x48001033)
g_bext=$(zaehle "$T/gegen.fz" 0xFE00707F 0x48005033)
# Weitere Formen am Erzeugnis: mit Zusage vorhanden, ohne nicht (Maske ohne shamt)
for spec in "ORN 0xFE00707F 0x40006033" "XNOR 0xFE00707F 0x40004033" "BSET 0xFE00707F 0x28001033" "BINV 0xFE00707F 0x68001033" "BSETI 0xFC00707F 0x28001013" "BCLRI 0xFC00707F 0x48001013" "BINVI 0xFC00707F 0x68001013" "BEXTI 0xFC00707F 0x48005013"; do
  set -- $spec
  nf=$(zaehle "$T/zb.fz" "$2" "$3"); nr=$(zaehle "$T/zb.ref" "$2" "$3")
  [ "$nr" = 0 ] && [ "$nf" -ge 1 ] && pr ok "$1: ohne Zusage 0, mit Zusage $nf" || pr no "$1: ref $nr fz $nf"
done
[ "$g_andn" = 0 ] && [ "$g_bclr" = 0 ] && [ "$g_bext" = 0 ] && pr ok "Gegenprobe: Zwischenglied zweimal gelesen -> ANDN/BCLR/BEXT je 0" || pr no "Gegenprobe: ANDN $g_andn BCLR $g_bclr BEXT $g_bext (erwartet 0)"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Zb-Verschmelzung (#2883)"
