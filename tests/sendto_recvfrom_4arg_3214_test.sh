#!/bin/bash
# tests/sendto_recvfrom_4arg_3214_test.sh — #3214: sys_recvfrom/sys_sendto mit vier
# Argumenten (die Form, die sema zulaesst) lasen r8/r9 (x86) bzw. x4/x5, a4/a5
# (arm64/riscv64) uninitialisiert: recvfrom endete mit EFAULT (-14), sendto las
# eine zufaellige Zieladresse.
#
# Gemessen wird die WIRKUNG: die gelesene Laenge (2 = "hi") und die gesendete (3),
# auf x86-64, arm64 und riscv64 gleich; dazu die sechs-Argument-Form, die ihre
# Werte behalten muss (Gegenseite). Auf x86 zusaetzlich am strace: addr/addrlen
# sind NULL.
set -u
cd "$(dirname "$0")/.."
. "$(dirname "$0")/lib/qemu.sh"
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/r.lyx" <<'LYX'
import std.alloc;
fn main(): int64 {
    var sv: int64 := alloc(8);
    var buf: int64 := alloc(16);
    sys_socketpair(1, 1, 0, sv);
    var a: int64 := peek32(sv);
    var b: int64 := peek32(sv + 4);
    sys_write(a, "hi"c, 2);
    var n: int64 := sys_recvfrom(b, buf, 16, 0);
    PrintLn(n);
    var m: int64 := sys_sendto(a, "xyz"c, 3, 0);
    PrintLn(m);
    var k: int64 := sys_recvfrom(b, buf, 16, 0, 0, 0);
    PrintLn(k);
    return 0;
}
LYX

pruefe() {   # $1 = Ziel, $2 = Emulator (leer = nativ)
  local Z="$1" EMU="$2" O="" AUS
  [ "$Z" != x86_64 ] && O="--target=$Z"
  if ! "$LYXC" --std-path=. $O "$T/r.lyx" -o "$T/r_$Z" > "$T/c.$Z" 2>&1; then
    nok "$Z: uebersetzt nicht" "$(grep -m1 -iE 'error' "$T/c.$Z" | cut -c1-90)"; return
  fi
  AUS="$(cd "$T" && ulimit -c 0 -v 8000000; timeout 60 $EMU "./r_$Z" 2>&1 | tr '\n' ' ')"
  rm -f "$T"/qemu_*.core
  [ "$AUS" = "2 3 3 " ] && ok "$Z: recvfrom liefert 2, sendto 3, Sechs-Argument-Form 3" \
    || nok "$Z: Laengen" "'$AUS' (2 3 3)"
}

pruefe x86_64 ""
if [ -n "${QEMU_ARM64:-}" ]; then pruefe arm64 "$QEMU_ARM64"; else echo "SKIP arm64: kein Emulator"; fi
if [ -n "${QEMU_RISCV64:-}" ]; then pruefe riscv64 "$QEMU_RISCV64"; else echo "SKIP riscv64: kein Emulator"; fi

if command -v strace >/dev/null 2>&1; then
  S="$(strace -e trace=recvfrom,sendto "$T/r_x86_64" 2>&1 | grep -E '^(recvfrom|sendto)')"
  if echo "$S" | grep -q 'recvfrom(.*, 16, 0, NULL, NULL)' && echo "$S" | grep -q 'sendto(.*, 3, 0, NULL, 0)'; then
    ok "x86_64 strace: addr/addrlen sind NULL/0"
  else nok "x86_64 strace" "$S"; fi
fi
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
