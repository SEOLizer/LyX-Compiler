#!/bin/bash
# #2883: MIN/MAX/MINU/MAXU (+zbb) aus dem Muster `if (x OP y) { d := w1 } else { d := w2 }`.
#
# Gemessen wird der WERT (jede Fassung gegen Python, 144 Paare aus Randwerten:
# INT64_MIN, -1, 0, 1, INT64_MAX, 2^32, -2^32 ...) und die ZAHL der Befehle am
# Erzeugnis (min/max/minu/maxu-Woerter, Maske funct7+funct3+opcode). Je Fall:
#   - ohne Zusage: 0 Befehle, Wert gleich (Seed-Pfad);
#   - mit +zbb: genau 1 Befehl, wo das Muster passt; 0 bei den Gegenproben.
# Gegenproben (Nebenwirkung im Zweig, Aufruf, Rechenausdruck im Arm): KEINE
# Verschmelzung, der Wert bleibt richtig.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
if [ -z "$QEMU_RISCV64" ]; then echo "SKIP: kein qemu-riscv64"; exit 77; fi
if ! command -v python3 >/dev/null 2>&1; then echo "SKIP: kein python3"; exit 77; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# Faelle: Name|Funktionsrumpf (Zeilen mit \n)|erwartete Befehle mit zbb|Modus (s=signed, u=unsigned)|Python-Formel
python3 -I - "$T" <<'PY'
import sys, os
T = sys.argv[1]
M = (1 << 64) - 1
def s64(v):
    v &= M
    return v - (1 << 64) if v >> 63 else v
def u64(v): return v & M
V = [-(1 << 63), -(1 << 63) + 1, -1, 0, 1, 2, 5, (1 << 63) - 1, 1 << 40, -(1 << 40), 1 << 32, -(1 << 32)]
PAIRS = [(a, b) for a in V for b in V]
def lit(v):
    v = s64(v)
    if v == -(1 << 63): return "((0 - 9223372036854775807) - 1)"
    if v < 0: return "(0 - %d)" % (-v)
    return "%d" % v
# (Name, Rumpf der Funktion f(a,b), erwartete Zahl Befehle mit zbb, Referenz(a,b)->int)
cases = [
  ("min_lt",  "if (a < b) { x := a; } else { x := b; }",  1, lambda a, b: min(s64(a), s64(b))),
  ("min_le",  "if (a <= b) { x := a; } else { x := b; }", 1, lambda a, b: min(s64(a), s64(b))),
  ("max_gt",  "if (a > b) { x := a; } else { x := b; }",  1, lambda a, b: max(s64(a), s64(b))),
  ("max_ge",  "if (a >= b) { x := a; } else { x := b; }", 1, lambda a, b: max(s64(a), s64(b))),
  ("max_lt",  "if (a < b) { x := b; } else { x := a; }",  1, lambda a, b: max(s64(a), s64(b))),
  ("min_gt",  "if (a > b) { x := b; } else { x := a; }",  1, lambda a, b: min(s64(a), s64(b))),
  ("minu_lt", "if ((a as uint64) < (b as uint64)) { x := a; } else { x := b; }", 1,
     lambda a, b: min(u64(a), u64(b))),
  ("maxu_gt", "if ((a as uint64) > (b as uint64)) { x := a; } else { x := b; }", 1,
     lambda a, b: max(u64(a), u64(b))),
  ("min_konst", "if (a < 5) { x := a; } else { x := 5; }", 1, lambda a, b: min(s64(a), 5)),
  ("min_gleich", "if (a < a) { x := a; } else { x := a; }", 1, lambda a, b: s64(a)),
  # Gegenproben: keine Verschmelzung
  ("gegen_nebenwirkung", "if (a < b) { x := a; cnt := cnt + 1; } else { x := b; }", 0,
     lambda a, b: min(s64(a), s64(b))),
  ("gegen_aufruf", "if (a < b) { x := id(a); } else { x := b; }", 0,
     lambda a, b: min(s64(a), s64(b))),
  ("gegen_ausdruck", "if (a < b) { x := a + 0; } else { x := b; }", 0,
     lambda a, b: min(s64(a), s64(b))),
]
manifest = []
for name, body, want, ref in cases:
    src = ["import std.io;", "var cnt: int64 := 0;",
           "fn id(v: int64): int64 { return v; }",
           "fn f(a: int64, b: int64): int64 {",
           "  var x: int64 := 0;",
           "  " + body,
           "  return x;",
           "}",
           "fn showHex(v: int64): void { var d: pchar := \"0123456789abcdef\"c; var i: int64 := 0; while (i < 16) { var n: int64 := (v >> (60 - i * 4)) & 15; PrintChar(StrCharAt(d, n)); i := i + 1; } PrintStr(\"\\n\"); }",
           "fn main(): int64 {"]
    exp = []
    for a, b in PAIRS:
        src.append("  showHex(f(%s, %s));" % (lit(a), lit(b)))
        exp.append("%016x" % (ref(a, b) & M))
    src.append("  return 0;")
    src.append("}")
    open(os.path.join(T, name + ".lyx"), "w").write("\n".join(src) + "\n")
    open(os.path.join(T, name + ".exp"), "w").write("\n".join(exp) + "\n")
    manifest.append("%s %d" % (name, want))
open(os.path.join(T, "manifest"), "w").write("\n".join(manifest) + "\n")
PY
[ -s "$T/manifest" ] || { echo "FAIL Erwartung nicht erzeugt"; exit 1; }

cat > "$T/zaehl.py" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
w = [int.from_bytes(d[i:i+4], 'little') for i in range(0x1000, len(d) - 3, 4)]
mask = {0x0A004033: 'min', 0x0A006033: 'max', 0x0A005033: 'minu', 0x0A007033: 'maxu'}
n = sum(1 for x in w if (x & 0xFE00707F) in mask)
print(n)
PY

ulimit -v 4000000
while read -r name want; do
  "$LYXC" --std-path="$REPO" --target=riscv64 "$T/$name.lyx" -o "$T/$name.base" > "$T/l.log" 2>&1 || { pr no "$name: Uebersetzung ohne Zusage (rc)"; continue; }
  "$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=+zbb "$T/$name.lyx" -o "$T/$name.zbb" > "$T/l.log" 2>&1 || { pr no "$name: Uebersetzung mit +zbb"; continue; }
  got_b=$( ( ulimit -c 0; timeout 120 "$QEMU_RISCV64" -cpu rv64 "$T/$name.base" 2>/dev/null ) )
  got_z=$( ( ulimit -c 0; timeout 120 "$QEMU_RISCV64" -cpu rv64,zbb=true "$T/$name.zbb" 2>/dev/null ) )
  if [ "$got_b" = "$(cat "$T/$name.exp")" ]; then pr ok "$name ohne Zusage: 144 Paare == Referenz"; else pr no "$name ohne Zusage: Wert weicht ab"; fi
  if [ "$got_z" = "$(cat "$T/$name.exp")" ]; then pr ok "$name mit +zbb: 144 Paare == Referenz"; else pr no "$name mit +zbb: Wert weicht ab"; fi
  nb=$(python3 -I "$T/zaehl.py" "$T/$name.base"); nz=$(python3 -I "$T/zaehl.py" "$T/$name.zbb")
  if [ "$nb" = 0 ] && [ "$nz" = "$want" ]; then pr ok "$name: min/max-Befehle ohne Zusage $nb, mit +zbb $nz (erwartet $want)"; else pr no "$name: ohne $nb, mit $nz (erwartet 0 / $want)"; fi
done < "$T/manifest"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: MIN/MAX/MINU/MAXU (#2883)"
