#!/bin/bash
# #2886 (c): SHA512SIG0/SIG1/SUM0/SUM1 (Zknh) als Builtins 840..843 und ihre
# Verwendung in std/crypto/sha512.lyx hinter TARGET_HAS_ZKNH + hwprobe.
#
# Gemessen wird der WERT:
#  - jedes der vier Builtins gegen die FIPS-180-4-Formeln in Python (mit
#    64-Bit-Umbruch) auf Randwerten (0, -1, INT64_MIN, INT64_MAX, Einzelbits)
#    unter qemu -cpu rv64,zknh=true;
#  - SHA-512/384 (Lyx, std.crypto.sha512) gegen Python hashlib (16 Digests) auf
#    riscv64 MIT Zknh (Befehlspfad) und OHNE Zknh (Rechenpfad);
#  - ohne Zusage bricht ein direkter Builtin-Aufruf laut ab (rc 1);
#  - beidseitig am Erzeugnis: die Befehlsworte stehen nur mit Zusage im Code.
# NICHT gemessen: echte Hardware (qemu emuliert die Erweiterung).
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

python3 -I - "$T" <<'PY'
import sys, hashlib
T = sys.argv[1]
M = (1 << 64) - 1
def rotr(x, n): return ((x >> n) | (x << (64 - n))) & M
def f(name, x):
    x &= M
    if name == "sig0": return rotr(x, 1) ^ rotr(x, 8) ^ (x >> 7)
    if name == "sig1": return rotr(x, 19) ^ rotr(x, 61) ^ (x >> 6)
    if name == "sum0": return rotr(x, 28) ^ rotr(x, 34) ^ rotr(x, 39)
    if name == "sum1": return rotr(x, 14) ^ rotr(x, 18) ^ rotr(x, 41)
V = [0, 1, 2, 0x80, 0xFFFFFFFF, 0x100000000, (1 << 63), (1 << 63) - 1, M,
     0x0123456789ABCDEF, 0xFEDCBA9876543210, 0x8000000000000001]
def s64(v):
    v &= M
    return v - (1 << 64) if v >> 63 else v
def lit(v):
    v = s64(v)
    if v == -(1 << 63): return "((0 - 9223372036854775807) - 1)"
    if v < 0: return "(0 - %d)" % (-v)
    return "%d" % v
src = []
main = []
exp = []
for nm in ("sig0", "sig1", "sum0", "sum1"):
    src.append("fn b_%s(x: int64): int64 { return sha512_%s(x); }" % (nm, nm.replace("sig", "sig").replace("sum", "sum")))
    for x in V:
        exp.append("%s %x" % (nm, f(nm, x)))
        main.append('  showHex(b_%s(%s), "%s");' % (nm, lit(x), nm))
src.append('fn showHex(v: int64, label: pchar): void { PrintStr(label); PrintStr(" "); var i: int64 := 0; while (i < 16) { var n: int64 := (v >> (60 - i * 4)) & 15; PrintChar(peek8(("0123456789abcdef"c as int64) + n)); i := i + 1; } PrintStr("\\n"); }')
src.append("fn main(): int64 {\n" + "\n".join(main) + "\n  return 0;\n}")
open(T + "/sb.lyx", "w").write("\n".join(src) + "\n")
open(T + "/sb.erw", "w").write("\n".join(exp) + "\n")
# SHA-512/384 Digests: wie tests/sha512_test.sh (Byte i = (7i+1)&255, "abc", Blockgrenzen)
dig = []
for alg in (hashlib.sha512, hashlib.sha384):
    for n in (0, 3, 111, 112, 127, 128, 129, 1000):
        m = b"abc" if n == 3 else bytes((i * 7 + 1) & 255 for i in range(n))
        dig.append(alg(m).hexdigest())
open(T + "/dig.erw", "w").write("\n".join(dig) + "\n")
PY
[ -s "$T/sb.erw" ] && [ -s "$T/dig.erw" ] || { echo "FAIL Erwartung nicht erzeugt"; exit 1; }

cat > "$T/dg.lyx" <<'LYX'
import std.io;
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
  var lens: int64 := 0;
  while (lens < 2) {
    var n: int64 := 0;
    while (n < 8) {
      var sz: int64 := 0;
      if (n == 0) { sz := 0; } else if (n == 1) { sz := 3; } else if (n == 2) { sz := 111; }
      else if (n == 3) { sz := 112; } else if (n == 4) { sz := 127; } else if (n == 5) { sz := 128; }
      else if (n == 6) { sz := 129; } else { sz := 1000; }
      if (lens == 0) { eins(sz, 512); } else { eins(sz, 384); }
      n += 1;
    }
    lens += 1;
  }
  return 0;
}
LYX

cat > "$T/direkt.lyx" <<'LYX'
import std.io;
fn main(): int64 {
  return sha512_sig0(5);
}
LYX

ulimit -v 4000000
"$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=+zknh "$T/sb.lyx" -o "$T/sb.zk" > "$T/l.log" 2>&1 || { echo "FAIL +zknh uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }
"$LYXC" --std-path="$REPO" --target=riscv64 "$T/sb.lyx" -o "$T/sb.base" > "$T/l.log" 2>&1 || { echo "FAIL rv64 uebersetzt nicht"; exit 1; }
"$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=+zknh "$T/dg.lyx" -o "$T/dg.zk" > "$T/l.log" 2>&1 || { echo "FAIL dg +zknh"; exit 1; }
"$LYXC" --std-path="$REPO" --target=riscv64 "$T/dg.lyx" -o "$T/dg.base" > "$T/l.log" 2>&1 || { echo "FAIL dg rv64"; exit 1; }
"$LYXC" --std-path="$REPO" --target=riscv64 "$T/direkt.lyx" -o "$T/direkt.base" > "$T/l.log" 2>&1 || { echo "FAIL direkt uebersetzt nicht"; exit 1; }

got_sb=$( ( ulimit -c 0; timeout 120 "$QEMU_RISCV64" -cpu rv64,zknh=true "$T/sb.zk" 2>/dev/null ) )
printf '%s\n' "$got_sb" > "$T/sb.out"
cmp_sb=$(python3 -I - "$T/sb.out" "$T/sb.erw" <<'PY'
import sys
got = [l.split() for l in open(sys.argv[1]) if l.strip()]
exp = [l.split() for l in open(sys.argv[2]) if l.strip()]
bad = [(g, e) for g, e in zip(got, exp) if g[0] != e[0] or int(g[-1], 16) != int(e[-1], 16)]
print(len(got), len(exp), len(bad))
for g, e in bad[:3]: print("  ist", g, "soll", e)
PY
)
read -r ng ne nb <<< "$(printf '%s\n' "$cmp_sb" | head -1)"
[ "$ng" = "$ne" ] && [ "$nb" = 0 ] && [ "$ne" -gt 0 ] && pr ok "SHA512SIG0/SIG1/SUM0/SUM1 (Builtins 840..843, +zknh) == FIPS-Formeln: $ne Werte" || { pr no "Builtins: $ng/$ne, $nb abweichend"; printf '%s\n' "$cmp_sb" | tail -n +2; }

got_dig=$( ( ulimit -c 0; timeout 240 "$QEMU_RISCV64" -cpu rv64,zknh=true "$T/dg.zk" 2>/dev/null ) )
[ "$got_dig" = "$(cat "$T/dig.erw")" ] && pr ok "riscv64 +zknh (Befehlspfad): SHA-512/384 == hashlib, 16 Digests" || pr no "riscv64 +zknh: Digests weichen ab"
got_dig2=$( ( ulimit -c 0; timeout 240 "$QEMU_RISCV64" -cpu rv64 "$T/dg.base" 2>/dev/null ) )
[ "$got_dig2" = "$(cat "$T/dig.erw")" ] && pr ok "riscv64 ohne Zknh (Rechenpfad): SHA-512/384 == hashlib, 16 Digests" || pr no "riscv64 ohne Zknh: Digests weichen ab"

( ulimit -c 0; "$QEMU_RISCV64" -cpu rv64 "$T/direkt.base" >/dev/null 2>&1 ); rc=$?
[ "$rc" = 1 ] && pr ok "ohne Zusage bricht der direkte Builtin-Aufruf laut ab (rc 1)" || pr no "ohne Zusage rc $rc (erwartet 1)"

zaehle() { od -An -v -tx4 -w4 "$1" | tr -d ' ' | python3 -I -c '
import sys
m, v = int(sys.argv[1], 16), int(sys.argv[2], 16)
print(sum(1 for ln in sys.stdin if ln.strip() and (int(ln, 16) & m) == v))' "$2" "$3"; }
nz=$(zaehle "$T/sb.zk" 0xFFF0707F 0x10601013); nb=$(zaehle "$T/sb.base" 0xFFF0707F 0x10601013)
[ "$nz" -ge 1 ] && [ "$nb" = 0 ] && pr ok "SHA512SIG0 im Erzeugnis: mit Zusage $nz, ohne $nb" || pr no "SHA512SIG0: mit $nz, ohne $nb"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: SHA-512 Zknh (#2886 c)"
