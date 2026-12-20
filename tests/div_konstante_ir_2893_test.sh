#!/usr/bin/env bash
# tests/div_konstante_ir_2893_test.sh — #2893: auf arm64/riscv64 Division und
# Rest durch eine Konstante ohne sdiv/div, und die Identitaeten ohne Rest.
#
# Geprueft wird am ERZEUGNIS und an den WERTEN, beide Seiten:
#   1. Divisoren 2..1000 und Zweierpotenzen bis 2^62 gegen die Division durch
#      einen Laufzeitwert, Dividenden mit Vorzeichen und Randwerten, bitgleich.
#   2. Die umgeformte Funktion enthaelt kein sdiv/div; die Funktion mit
#      variablem Divisor behaelt es (sonst waere auch "alles weg" gruen).
#   3. `x * 1`, `x + 0`, `x | 0`, `x & -1`, `0 + x`: weder mul noch lsl;
#      `x * 3` und `3 * x` bleiben mul.
#   4. uint64 durch 2^k: Schieben, richtiger Wert.
#   5. SecureZero behaelt seine Nullschreibungen (Toteliminierung, Nachtrag).
# Exit 77 = qemu/binutils fehlen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
for t in ${QEMU_ARM64:-qemu-fehlt} ${QEMU_RISCV64:-qemu-fehlt} aarch64-linux-gnu-objdump riscv64-linux-gnu-objdump python3; do
  command -v "$t" >/dev/null || { echo "SKIP: $t fehlt"; exit 77; }
done
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0; PASS=0
ok()  { PASS=$((PASS+1)); echo "  PASS $1"; }
bad() { FAIL=$((FAIL+1)); echo "  FAIL $1"; }
baue() { "$LYXC" "$1" --std-path="$ROOT" --target="$2" --opt="$3" -o "$4" >"$TMP/log" 2>&1 || { head "$TMP/log"; bad "Uebersetzung $1 $2 $3"; return 1; }; }

python3 - "$TMP/d.lyx" <<'PY'
import sys
ds = list(range(2, 1001)) + [1 << k for k in range(10, 63)] + [10**6, 10**12, (1 << 62) - 1]
L = []
for i, d in enumerate(ds):
    L.append("fn q%d(n: int64): int64 { return n / %d; }" % (i, d))
    L.append("fn r%d(n: int64): int64 { return n %% %d; }" % (i, d))
L.append("fn lq(n: int64, d: int64): int64 { return n / d; }")
L.append("fn lr(n: int64, d: int64): int64 { return n % d; }")
L.append("fn nv(j: int64): int64 {")
for j, v in enumerate(["1 << 63", "0 - 1000003", "0 - 1", "0", "1", "1000003"]):
    L.append("  if (j == %d) { return %s; }" % (j, v))
L.append("  return (1 << 62) + ((1 << 62) - 1);\n}")
L.append("fn main(): int64 {\n  var bad: int64 := 0;\n  var j: int64 := 0;\n  while (j < 7) {\n    var n: int64 := nv(j);")
for i, d in enumerate(ds):
    L.append("    if (q%d(n) != lq(n, %d)) { bad := bad + 1; }\n    if (r%d(n) != lr(n, %d)) { bad := bad + 1; }" % (i, d, i, d))
L.append('    j := j + 1;\n  }\n  if (bad == 0) { PrintStr("OK"c); } else { PrintStr("BAD"c); }\n  return 0;\n}')
open(sys.argv[1], "w").write("\n".join(L))
PY

cat > "$TMP/s.lyx" <<'EOS'
fn ident(x: int64): int64 {
  var a: int64 := x * 1;
  var b: int64 := a + 0;
  var e: int64 := b | 0;
  var f: int64 := e & 0 - 1;
  var g: int64 := 0 + f;
  var h: int64 := 1 * g;
  return h;
}
fn drei(x: int64): int64 { return x * 3; }
fn links(x: int64): int64 { return 3 * x; }
fn sieben(x: int64): int64 { return x / 7; }
fn variabel(x: int64, d: int64): int64 { return x / d; }
fn main(): int64 {
  var u: uint64 := 18446744073709551614 as uint64;
  if ((u / 4) >> 56 != 63) { return 1; }
  if (u % 16 != 14) { return 2; }
  return ident(5) + drei(2) + links(2) + sieben(70) + variabel(100, 10);
}
EOS

for paar in arm64:aarch64 riscv64:riscv64; do
  z=${paar%:*}; q=${paar#*:}
  if baue "$TMP/d.lyx" "$z" O2 "$TMP/d_$z"; then
    r="$(qemu-$q "$TMP/d_$z")"; [ "$r" = OK ] && ok "$z: Divisoren bitgleich" || bad "$z: Divisoren ($r)"
  fi
  if baue "$TMP/s.lyx" "$z" O2 "$TMP/s_$z"; then
    qemu-$q "$TMP/s_$z"; rc=$?; [ $rc -eq 37 ] && ok "$z: Werte (rc 37)" || bad "$z: Werte rc $rc"
  fi
done

# Erzeugnis: Befehle je Funktion. Funktionsgrenzen: von ret zu ret, in
# Quellreihenfolge (ident, drei, links, sieben, variabel).
# Vor der ersten Funktion steht _start (mit slli/mul-freiem, aber eigenem Code):
# der Puffer beginnt nach dem letzten ecall/svc davor neu.
rumpf() { "$1-objdump" -D -b binary -m "$2" --no-show-raw-insn -z "$3" | awk -v n="$4" '/:\t/{split($0,a,"\t"); m=a[2]; if (m=="ecall" || m=="svc") {buf=""; next} if (m=="ret") {k++; if (k==n) {printf "%s", buf; exit} buf=""; next} buf=buf m" "a[3]"\n"}'; }
idx_start() { "$1-objdump" -D -b binary -m "$2" --no-show-raw-insn -z "$3" | awk '/:\t/{split($0,a,"\t"); if (a[2]=="ret") k++; if (a[2]=="mul") {print k+1; exit}}'; }
for paar in arm64:aarch64-linux-gnu:aarch64:sdiv:smulh:lsl riscv64:riscv64-linux-gnu:riscv:rv64:div:mulh:sll; do
  IFS=: read -r z pre arch a b c d <<<"$paar"
  if [ "$z" = riscv64 ]; then march="riscv:rv64"; dv=div; mh=mulh; sl=sll; else march=aarch64; dv=sdiv; mh=smulh; sl=lsl; fi
  f="$TMP/s_$z"; [ -f "$f" ] || continue
  # `drei` ist die erste Funktion mit mul; ident steht direkt davor.
  nd=$(idx_start "$pre" "$march" "$f")
  [ -n "$nd" ] || { bad "$z: x*3 ohne mul"; continue; }
  if rumpf "$pre" "$march" "$f" $((nd-1)) | grep -Eqw "mul|$sl|${sl}i|$dv"; then bad "$z: Identitaeten lassen mul/Schieben stehen"; else ok "$z: Identitaeten restlos"; fi
  rumpf "$pre" "$march" "$f" $((nd+1)) | grep -qw mul && ok "$z: 3*x bleibt mul" || bad "$z: 3*x ohne mul"
  s="$(rumpf "$pre" "$march" "$f" $((nd+2)))"
  { grep -qw "$mh" <<<"$s" && ! grep -qw "$dv" <<<"$s"; } && ok "$z: x/7 ueber $mh ohne $dv" || bad "$z: x/7"
  rumpf "$pre" "$march" "$f" $((nd+3)) | grep -qw "$dv" && ok "$z: variabler Divisor behaelt $dv" || bad "$z: variabler Divisor"
done

# x86: die Faktorfolge (movabs + imul) bleibt, gemeinsame Rechnung in src/magie.lyx
if baue "$TMP/s.lyx" x86_64 O2 "$TMP/s_x"; then
  "$TMP/s_x"; rc=$?; [ $rc -eq 37 ] && ok "x86: Werte" || bad "x86: rc $rc"
  objdump -D -b binary -mi386:x86-64 -z "$TMP/s_x" | grep -q '\$0x4924924924924925' && ok "x86: Magie fuer /7" || bad "x86: Magie fuer /7 fehlt"
fi

# SecureZero: der Nullschreibbefehl bleibt, auch wenn niemand den Puffer liest.
cat > "$TMP/z.lyx" <<'EOS'
import std.alloc;
import std.crypto.ct;
fn main(): int64 {
  var p: int64 := alloc(64);
  poke8(p, 7);
  SecureZero(p, 64);
  return 0;
}
EOS
if baue "$TMP/z.lyx" arm64 O2 "$TMP/z"; then
  n=$(aarch64-linux-gnu-objdump -D -b binary -m aarch64 -z "$TMP/z" | grep -cw strb)
  [ "$n" -ge 2 ] && ok "SecureZero: Nullschreibung vorhanden ($n strb)" || bad "SecureZero: nur $n strb"
fi

echo "div_konstante_ir_2893: $PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
