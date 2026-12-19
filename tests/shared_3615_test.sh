#!/usr/bin/env bash
# tests/shared_3615_test.sh -- #3615, drei Punkte:
#  1. Meldung nennt Zahl und Ursache: Gleitkomma-Export mit 9 Parametern
#     (arm64, riscv --shared) -- vorher nur "mehr als acht Parametern".
#  2. win64 --shared schrieb still eine .exe unter dem Namen der .dll. Jetzt
#     laut abgewiesen, keine Datei.
#  3. riscv-.so war fuer ld unsichtbar (nm -D: keine Symbole, undefined
#     reference). Gemessen: Programm gegen die .so linken und unter qemu laufen
#     lassen; der Rueckgabewert ist die Wirkung (f(7) = 7).
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"; LYXC=$(realpath "$LYXC")
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. tests/lib/qemu.sh
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null
cd "$T" || exit 1

printf '@export\npub fn f(a: f32, b: f32, c: f32, d: f32, e: f32, g: f32, h: f32, i: f32, j: f32): f32 { return a; }\nfn main(): int64 { return 0; }\n' > f9.lyx
for t in riscv arm64; do
  out=$("$LYXC" f9.lyx --target=$t --shared -o f9_$t.so 2>&1); rc=$?
  if [ $rc -ne 0 ] && echo "$out" | grep -qF "mit 9 Parametern, davon Gleitkomma"; then ok "f9-$t"
  else nok "f9-$t" "rc=$rc"; fi
done

out=$("$LYXC" f9.lyx --target=win64 --shared -o f9.dll 2>&1); rc=$?
if [ $rc -ne 0 ] && echo "$out" | grep -qF "windows --shared" && [ ! -e f9.dll ]; then ok win64-shared
else nok win64-shared "rc=$rc"; fi

# riscv-.so: ld muss die Exporte sehen und das Programm darauf laufen
RAS=$(command -v riscv64-linux-gnu-as); RLD=$(command -v riscv64-linux-gnu-ld)
if [ -z "$RAS" ] || [ -z "$RLD" ] || [ -z "$QEMU_RISCV64" ]; then
  echo "SKIP riscv-ld: riscv64-linux-gnu-as/-ld oder qemu-riscv64 fehlt"
else
  printf '@export\npub fn f(a: int64, b: int64, c: int64, d: int64, e: int64, g: int64, h: int64, i: int64, j: int64): int64 { return a; }\nfn main(): int64 { return 0; }\n' > i9.lyx
  if "$LYXC" i9.lyx --target=riscv --shared -o libi9.so >/dev/null 2>&1; then
    cat > m.s <<'ASM'
  .globl _start
  .text
_start:
  li a0, 7
  call f
  li a7, 93
  ecall
ASM
    if "$RAS" -march=rv64gc -mabi=lp64d m.s -o m.o 2>/dev/null \
       && "$RLD" -o prog -dynamic-linker /lib/ld-linux-riscv64-lp64d.so.1 m.o libi9.so 2>link.txt; then
      LD_LIBRARY_PATH="$T" "$QEMU_RISCV64" -L /usr/riscv64-linux-gnu ./prog; rc=$?
      if [ $rc -eq 7 ]; then ok riscv-so-ld-lauf; else nok riscv-so-ld-lauf "rc=$rc (erwartet 7)"; fi
    else nok riscv-so-ld-lauf "ld weist die .so ab: $(head -c 200 link.txt 2>/dev/null)"; fi
  else nok riscv-so-ld-lauf "riscv --shared uebersetzt nicht"; fi
fi

echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
