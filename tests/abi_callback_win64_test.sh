#!/usr/bin/env bash
# tests/abi_callback_win64_test.sh — #3554 (win64) und der x86-Teil von #3552:
# eine Lyx-Funktion, deren Name an einen fn(...)-Parameter einer extern-Funktion
# geht, ruft C ueber die C-ABI-Huelle (__lyx_cb_huelle_<Name>), nicht ueber den
# Lyx-Eintrag.
#
# 1. Matrix c-cb auf win64 und x86 (SysV): jede Signatur, jede Position einzeln.
#    Gefordert: ABWEICHUNG=0, FEHLER=0, und mindestens eine gemessene Zelle.
# 2. Probe win64: der C-Aufrufer prueft die Rueckgabe UND, dass rsi, rdi und xmm6
#    den Aufruf ueberstehen (callee-saved nach Microsoft-x64). Erwartet
#    775000000000001 = Rueckgabe 775 und Flag 1.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
export LYXC
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

CLANG="$(command -v clang || command -v clang-21 || command -v clang-20 || command -v clang-19 || command -v clang-18)"
WINLD="$(command -v lld-link || true)"
if [ -z "$WINLD" ] && command -v rustc >/dev/null; then
  WINLD="$(ls "$(rustc --print sysroot)"/lib/rustlib/*/bin/gcc-ld/lld-link 2>/dev/null | head -1)"
fi
LAUF="$(command -v wine64 || command -v wine)"
{ [ -n "$CLANG" ] && [ -n "$WINLD" ] && [ -n "$LAUF" ]; } || { echo "FAIL win64 NICHT GEMESSEN: clang, lld-link oder wine fehlt"; exit 1; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

# 1. Matrix
aus="$(bash "$ROOT/tools/abi_matrix.sh" -z "win64 x86" -w c-cb -m 6)"; rc=$?
if [ $rc = 0 ] && grep -qE '^win64: OK=[1-9][0-9]* ABWEICHUNG=0 FEHLER=0 BEKANNT=0 ' <<<"$aus" \
   && grep -qE '^x86: OK=[1-9][0-9]* ABWEICHUNG=0 FEHLER=0 BEKANNT=0 ' <<<"$aus"; then
  ok "Matrix c-cb win64+x86: ABWEICHUNG=0, FEHLER=0, ohne Marken"
else
  nok "Matrix c-cb rc=$rc"; grep -E '^(ABWEICHUNG|FEHLER|win64:|x86:)' <<<"$aus" | cut -c1-220 | head -8
fi

# 2. Probe: Rueckgabe und callee-saved Register
cat > "$T/cs.c" <<'CEOF'
/* Microsoft-x64-Aufrufer: setzt rsi, rdi, xmm6, ruft f(3, 4) und prueft sie danach. */
__declspec(dllexport) long long d1(void *f) {
  unsigned long long si = 0x7777, di = 0x8888, x6 = 0x1234;
  unsigned long long rsi_a, rdi_a, x6_a, ret;
  __asm__ volatile(
    "movq %[si], %%rsi\n\t"
    "movq %[di], %%rdi\n\t"
    "movq %[x6], %%xmm6\n\t"
    "mov %%rsp, %%r12\n\t"
    "and $-16, %%rsp\n\t"
    "sub $32, %%rsp\n\t"
    "mov $3, %%ecx\n\t"
    "mov $4, %%edx\n\t"
    "call *%[f]\n\t"
    "mov %%r12, %%rsp\n\t"
    "movq %%rsi, %[sa]\n\t"
    "movq %%rdi, %[da]\n\t"
    "movq %%xmm6, %[xa]\n\t"
    "movq %%rax, %[r]\n\t"
    : [sa] "=m"(rsi_a), [da] "=m"(rdi_a), [xa] "=m"(x6_a), [r] "=m"(ret)
    : [si] "m"(si), [di] "m"(di), [x6] "m"(x6), [f] "r"(f)
    : "rax", "rcx", "rdx", "r8", "r9", "r10", "r11", "rsi", "rdi", "r12",
      "xmm0", "xmm1", "xmm2", "xmm3", "xmm4", "xmm5", "xmm6", "xmm7", "xmm8",
      "xmm9", "xmm10", "xmm11", "xmm12", "xmm13", "xmm14", "xmm15", "memory", "cc");
  return (long long)ret * 1000000000000LL
       + (long long)((rsi_a == 0x7777) && (rdi_a == 0x8888) && (x6_a == 0x1234));
}
CEOF
cat > "$T/cs.lyx" <<'LEOF'
import std.io;
@cap(system.ffi)
extern fn d1(f: fn(int32, int32): int32): int64 link "libcs.dll";
// Viele Ganzzahl-Temporaere: der Lyx-Code darf rdi/rsi frei verbrauchen.
fn k1(p0: int32, p1: int32): int32 {
  var a: int64 := p0 as int64 * 7;
  var b: int64 := p1 as int64 * 9;
  var c: int64 := a * b + a - b;
  return (c % 1000) as int32 + p0 * 10 + p1;
}
fn main(): int64 {
  PrintInt(d1(k1)); PrintLn("");
  return 0;
}
LEOF
"$CLANG" --target=x86_64-pc-windows-msvc -O1 -ffreestanding -fno-builtin -w -c "$T/cs.c" -o "$T/cs.obj" \
  && "$WINLD" /dll /noentry /nodefaultlib /out:"$T/libcs.dll" "$T/cs.obj" >/dev/null 2>&1 \
  || { nok "Probe: C-Gegenstelle baut nicht"; echo "PASS/FAIL: $PASS/$FAIL"; exit 1; }
rc=0
"$LYXC" --target=win64 --std-path="$ROOT" "$T/cs.lyx" -o "$T/cs.exe" >"$T/log" 2>&1 || rc=$?
if [ $rc != 0 ]; then nok "Probe: lyxc rc=$rc: $(grep -m1 -i error "$T/log")"
else
  out="$(cd "$T" && WINEDEBUG=-all timeout 60 "$LAUF" cs.exe 2>/dev/null | tr -d '\r')"
  if [ "$out" = "775000000000001" ]; then ok "Probe win64: Rueckgabe 775, rsi/rdi/xmm6 erhalten"
  else nok "Probe win64: erwartet 775000000000001, bekam '$out'"; fi
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
