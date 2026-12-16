#!/bin/bash
# #2886 (a), Rest: die int64-AES-256-Helfer (aes256_subrow, aes256_keyexp) und
# damit AES256CTR / AES256CTRDRBG* rufen die S-Box ueber aesSubX(b, xp): mit
# Zusage +zbkx UND Faehigkeit XPERM8, sonst SubByte (GF_inv_simple-Suche).
#
# Gemessen wird der WERT: AES256CTR (std.crypto.aes) fuer 14 Laengen (0, 1, 15,
# 16, 17, 31, 32, 33, 63, 64, 65, 77, 100, 1000 Byte) gegen den Keystream von
# `openssl enc -aes-256-ctr` (Zaehler 128 Bit big-endian, wie ctr_inc).
# Wege: riscv64 mit +zbkx (XPERM8), riscv64 ohne Zusage (SubByte), x86-64.
# Erzeugnis-Beleg (qemu -d in_asm und -d exec):
#  (a) XPERM8 steht im Uebersetzungslog des +zbkx-Laufs, nicht im Basislauf;
#  (b) der Basislauf fuehrt deutlich mehr Uebersetzungsbloecke aus (die
#      GF_inv_simple-Suche je Byte), der +zbkx-Lauf deutlich weniger.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
if [ -z "$QEMU_RISCV64" ]; then echo "SKIP: kein qemu-riscv64"; exit 77; fi
if ! command -v openssl >/dev/null 2>&1; then echo "SKIP: kein openssl"; exit 77; fi
if ! command -v python3 >/dev/null 2>&1; then echo "SKIP: kein python3"; exit 77; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

LENS="0 1 15 16 17 31 32 33 63 64 65 77 100 1000"
KEY=$(python3 -I -c 'print(bytes((i*11+5)&255 for i in range(32)).hex())')
IV=$(python3 -I -c 'print(bytes((i*13+9)&255 for i in range(16)).hex())')
python3 -I - "$T" "$KEY" "$IV" $LENS <<'PY'
import sys, os, subprocess
T, KEY, IV = sys.argv[1], sys.argv[2], sys.argv[3]
lens = [int(x) for x in sys.argv[4:]]
pt = lambda n: bytes((i*7+1) & 255 for i in range(n))
exp = []
for n in lens:
    p = os.path.join(T, "pt%d.bin" % n)
    open(p, "wb").write(pt(n))
    if n == 0:
        exp.append("")
        continue
    out = subprocess.run(["openssl", "enc", "-aes-256-ctr", "-K", KEY, "-iv", IV, "-in", p],
                         capture_output=True, check=True).stdout
    exp.append(out.hex())
open(os.path.join(T, "ctr.exp"), "w").write("\n".join(exp) + "\n")
body = ["import std.io;", "import std.crypto.aes;", "",
        "fn hex(p: int64, n: int64) {",
        "  var zif: pchar := \"0123456789abcdef\"c;",
        "  var i: int64 := 0;",
        "  while (i < n) {",
        "    var b: int64 := peek8(p + i);",
        "    PrintChar(peek8((zif as int64) + ((b >> 4) & 15)));",
        "    PrintChar(peek8((zif as int64) + (b & 15)));",
        "    i := i + 1;",
        "  }",
        "  PrintStr(\"\\n\");",
        "}", "fn run(n: int64) {",
        "  var key: int64 := alloc(32);",
        "  var iv: int64 := alloc(16);",
        "  var ib: int64 := alloc(n + 1);",
        "  var ob: int64 := alloc(n + 1);",
        "  var i: int64 := 0;",
        "  while (i < 32) { poke8(key + i, (i * 11 + 5) & 255); i := i + 1; }",
        "  i := 0; while (i < 16) { poke8(iv + i, (i * 13 + 9) & 255); i := i + 1; }",
        "  i := 0; while (i < n) { poke8(ib + i, (i * 7 + 1) & 255); i := i + 1; }",
        "  AES256CTR(key, iv, ib, n, ob);",
        "  hex(ob, n);",
        "}", "fn main(): int64 {"]
body += ["  run(%d);" % n for n in lens]
body += ["  return 0;", "}"]
open(os.path.join(T, "ctr.lyx"), "w").write("\n".join(body) + "\n")
PY
[ -s "$T/ctr.exp" ] || { echo "FAIL Erwartung nicht erzeugt"; exit 1; }
N=$(wc -l < "$T/ctr.exp")

ulimit -v 4000000
"$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=+zbkx "$T/ctr.lyx" -o "$T/ctr.zk" > "$T/l.log" 2>&1 || { echo "FAIL +zbkx uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }
"$LYXC" --std-path="$REPO" --target=riscv64 "$T/ctr.lyx" -o "$T/ctr.base" > "$T/l.log" 2>&1 || { echo "FAIL rv64 uebersetzt nicht"; exit 1; }
"$LYXC" --std-path="$REPO" "$T/ctr.lyx" -o "$T/ctr.x86" > "$T/l.log" 2>&1 || { echo "FAIL x86 uebersetzt nicht"; exit 1; }

exp=$(cat "$T/ctr.exp")
got=$( ( ulimit -c 0; timeout 600 "$QEMU_RISCV64" -cpu rv64,zbkx=true "$T/ctr.zk" 2>/dev/null ) )
[ "$got" = "$exp" ] && pr ok "riscv64 +zbkx (XPERM8): AES256CTR fuer $N Laengen == openssl" || pr no "riscv64 +zbkx: Keystream weicht ab"
got=$( ( ulimit -c 0; timeout 600 "$QEMU_RISCV64" -cpu rv64 "$T/ctr.base" 2>/dev/null ) )
[ "$got" = "$exp" ] && pr ok "riscv64 ohne Zusage (SubByte): AES256CTR fuer $N Laengen == openssl" || pr no "riscv64 ohne Zusage: Keystream weicht ab"
got=$( ( ulimit -c 0; timeout 600 "$T/ctr.x86" 2>/dev/null ) )
[ "$got" = "$exp" ] && pr ok "x86-64: AES256CTR fuer $N Laengen == openssl" || pr no "x86-64: Keystream weicht ab"

( ulimit -c 0; timeout 600 "$QEMU_RISCV64" -cpu rv64,zbkx=true -d in_asm -D "$T/inasm.log" "$T/ctr.zk" >/dev/null 2>&1 )
nx=$(grep -c "xperm8" "$T/inasm.log" 2>/dev/null); nx=${nx:-0}
[ "$nx" -ge 1 ] && pr ok "XPERM8 im Uebersetzungslog des +zbkx-Laufs ($nx Stellen)" || pr no "XPERM8 fehlt im +zbkx-Lauf"
( ulimit -c 0; timeout 600 "$QEMU_RISCV64" -cpu rv64 -d in_asm -D "$T/inasm0.log" "$T/ctr.base" >/dev/null 2>&1 )
nb=$(grep -c "xperm8" "$T/inasm0.log" 2>/dev/null); nb=${nb:-0}
[ "$nb" = 0 ] && pr ok "ohne Zusage kein XPERM8 im Lauf" || pr no "ohne Zusage XPERM8 im Lauf: $nb"

# Ausfuehrte Uebersetzungsbloecke (-d exec, ohne Verkettung): Die GF-Suche laeuft je
# Byte mehrfach, der XPERM8-Pfad nicht.
( ulimit -c 0; timeout 600 "$QEMU_RISCV64" -cpu rv64,zbkx=true -d exec,nochain -D "$T/exz.log" "$T/ctr.zk" >/dev/null 2>&1 )
( ulimit -c 0; timeout 600 "$QEMU_RISCV64" -cpu rv64 -d exec,nochain -D "$T/exb.log" "$T/ctr.base" >/dev/null 2>&1 )
cz=$(grep -c "^Trace" "$T/exz.log" 2>/dev/null); cb=$(grep -c "^Trace" "$T/exb.log" 2>/dev/null)
cz=${cz:-0}; cb=${cb:-0}
[ "$cz" -gt 0 ] && [ "$cb" -gt $((cz * 3)) ] && pr ok "ausgefuehrte Bloecke: ohne Zusage $cb, mit +zbkx $cz (GF-Suche entfaellt)" || pr no "ausgefuehrte Bloecke: ohne $cb, mit $cz"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: AES-256-CTR ueber XPERM8 (#2886 a, Rest)"
