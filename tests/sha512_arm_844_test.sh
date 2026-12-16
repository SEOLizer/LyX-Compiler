#!/bin/bash
# #2886 (c), arm64: sha512_compress (Builtin 844, FEAT_SHA512 SHA512H/H2/SU0/SU1)
# und std.crypto.sha512 darueber (Weiche TARGET_HAS_SHA512 + CpuArmHasSHA512).
#
# Gemessen wird der WERT gegen hashlib (SHA-512 und SHA-384, acht Laengen um die
# Blockgrenzen 111/112/127/128/129 und 1000 Byte):
#   1. arm64 mit +sha512 unter qemu-aarch64 -cpu max (Befehlspfad);
#   2. arm64 ohne Zusage unter -cpu max (Rechenpfad);
#   3. arm64 mit +sha512 unter -cpu cortex-a57 (KEIN FEAT_SHA512): die Faehigkeit
#      faellt auf den Rechenpfad zurueck, kein SIGILL;
#   4. der Builtin direkt ohne Zusage: lauter Abbruch rc 1.
# BEIDSEITIG am Erzeugnis: SHA512H (0xCE608000) steht nur mit Zusage im Code.
# Grenze: qemu emuliert FEAT_SHA512; keine echte arm64-Hardware in dieser Umgebung.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
if [ -z "$QEMU_ARM64" ]; then echo "FAIL qemu-aarch64 fehlt: ohne Ausfuehrung keine Wirkung"; exit 1; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

python3 -I - "$T" <<'PY'
import sys, os, hashlib
T = sys.argv[1]
def msg(n):
    return b"abc" if n == 3 else bytes((i * 7 + 1) & 255 for i in range(n))
LENS = [0, 3, 111, 112, 127, 128, 129, 1000]
src = """import std.io;
import std.alloc;
import std.crypto.sha512;

fn hex(out: int64, n: int64): void {
  var d: pchar := "0123456789abcdef"c;
  var i: int64 := 0;
  while (i < n) {
    var b: int64 := peek8(out + i);
    PrintChar(StrCharAt(d, (b >> 4) & 15)); PrintChar(StrCharAt(d, b & 15));
    i := i + 1;
  }
  PrintLn("");
}

fn eins(n: int64, lang: int64): void {
  var m: int64 := alloc(n + 4);
  var i: int64 := 0;
  while (i < n) { poke8(m + i, (i * 7 + 1) & 255); i := i + 1; }
  if (n == 3) { poke8(m, 97); poke8(m + 1, 98); poke8(m + 2, 99); }
  var ctx: int64 := alloc(Sha512CtxSize());
  var out: int64 := alloc(64);
  if (lang == 512) { Sha512Init(ctx); } else { Sha384Init(ctx); }
  Sha512Update(ctx, m, n);
  if (lang == 512) { Sha512Final(ctx, out); } else { Sha384Final(ctx, out); }
  hex(out, lang / 8);
}

fn main(): int64 {
  var lang: int64 := 512;
  while (lang >= 384) {
"""
exp = []
for lang in (512, 384):
    for n in LENS:
        src_line = "    eins(%d, %d);" % (n, lang)
        exp.append((hashlib.sha512 if lang == 512 else hashlib.sha384)(msg(n)).hexdigest())
# die Schleife oben ist nur Rahmen; die Aufrufe stehen direkt im Hauptteil
calls = []
for lang in (512, 384):
    for n in LENS:
        calls.append("  eins(%d, %d);" % (n, lang))
src = src.replace("  var lang: int64 := 512;\n  while (lang >= 384) {\n", "")
src += "\n".join(calls) + "\n  return 0;\n}\n"
open(os.path.join(T, "sha.lyx"), "w").write(src)
open(os.path.join(T, "sha.exp"), "w").write("\n".join(exp) + "\n")
open(os.path.join(T, "direkt.lyx"), "w").write(
    "import std.alloc;\nfn main(): int64 {\n  var st: int64 := alloc(64);\n  var d: int64 := alloc(128);\n"
    "  sha512_compress(st, d, 1);\n  return 0;\n}\n")
PY
[ -s "$T/sha.exp" ] || { echo "FAIL Erwartung nicht erzeugt"; exit 1; }
N=$(wc -l < "$T/sha.exp")

ulimit -v 4000000
"$LYXC" --std-path="$REPO" --target=arm64 --target-cpu=+sha512 "$T/sha.lyx" -o "$T/sha.zk" > "$T/l.log" 2>&1 || { echo "FAIL +sha512 uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }
"$LYXC" --std-path="$REPO" --target=arm64 "$T/sha.lyx" -o "$T/sha.base" > "$T/l.log" 2>&1 || { echo "FAIL arm64 ohne Zusage uebersetzt nicht"; exit 1; }
"$LYXC" --std-path="$REPO" --target=arm64 "$T/direkt.lyx" -o "$T/direkt.base" > "$T/l.log" 2>&1 || { echo "FAIL direkt uebersetzt nicht"; exit 1; }

exp=$(cat "$T/sha.exp")
got=$( ( ulimit -c 0; timeout 300 "$QEMU_ARM64" -L /usr/aarch64-linux-gnu -cpu max "$T/sha.zk" 2>/dev/null ) )
[ "$got" = "$exp" ] && pr ok "arm64 +sha512, qemu -cpu max (Befehlspfad): $N Digests SHA-512/384 == hashlib" || pr no "arm64 +sha512 -cpu max: Digests weichen ab"
got=$( ( ulimit -c 0; timeout 300 "$QEMU_ARM64" -L /usr/aarch64-linux-gnu -cpu max "$T/sha.base" 2>/dev/null ) )
[ "$got" = "$exp" ] && pr ok "arm64 ohne Zusage, qemu -cpu max (Rechenpfad): $N Digests == hashlib" || pr no "arm64 ohne Zusage: Digests weichen ab"
got=$( ( ulimit -c 0; timeout 300 "$QEMU_ARM64" -L /usr/aarch64-linux-gnu -cpu cortex-a57 "$T/sha.zk" 2>/dev/null ) ); rc=$?
[ "$got" = "$exp" ] && pr ok "arm64 +sha512 auf CPU ohne FEAT_SHA512 (cortex-a57): Rueckfall, $N Digests == hashlib" || pr no "arm64 +sha512 auf cortex-a57: Digests weichen ab"

( ulimit -c 0; "$QEMU_ARM64" -L /usr/aarch64-linux-gnu -cpu max "$T/direkt.base" >/dev/null 2>&1 ); rc=$?
[ "$rc" = 1 ] && pr ok "sha512_compress ohne Zusage bricht laut ab (rc 1)" || pr no "sha512_compress ohne Zusage: rc $rc (erwartet 1)"

cnt() { python3 -I -c '
import sys
d = open(sys.argv[1], "rb").read()
w = [int.from_bytes(d[i:i+4], "little") for i in range(0, len(d) - 3, 4)]
print(sum(1 for x in w if (x & 0xFFE0FC00) == 0xCE608000))' "$1"; }
nz=$(cnt "$T/sha.zk"); nb=$(cnt "$T/sha.base")
[ "$nz" -ge 1 ] && [ "$nb" = 0 ] && pr ok "SHA512H im Erzeugnis: mit +sha512 $nz, ohne $nb" || pr no "SHA512H: mit $nz, ohne $nb"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: SHA-512 auf arm64 (#2886 c, Builtin 844)"
