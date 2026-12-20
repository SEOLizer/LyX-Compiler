#!/usr/bin/env bash
# #3558: riscv64 gibt einen @export-Rueckgabewert uint32 nach der LP64-ABI
# sign-erweitert in a0 zurueck. Ein C-Aufrufer, der mit -O1 uebersetzt, zieht
# den Vergleich auf dem sign-erweiterten Registerwert zusammen; liegt in a0
# nur die null-erweiterte Form, meldet er einen falschen Wert, obwohl die
# unteren 32 Bit stimmen. Gemessen wird die Wirkung: der C-Vergleich unter
# qemu-riscv64 bei -O1 (der Fehlerfall lief dort rot).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
FAIL=0
CC=riscv64-linux-gnu-gcc
command -v "$CC" >/dev/null || { echo "FAIL $CC fehlt"; exit 1; }
[ -n "$QEMU_RISCV64" ] || { echo "FAIL qemu-riscv64 fehlt"; exit 1; }
cat > "$T/abi.lyx" <<'LYX'
@export
fn e(): uint32 {
    var a: uint32 := 4000000021;
    return a;
}
fn main(): int64 { return 0; }
LYX
cat > "$T/host.c" <<'C'
#include <dlfcn.h>
#include <stdio.h>
int main(void) {
  void *h = dlopen("./liblyx.so", RTLD_NOW);
  if (!h) { puts(dlerror()); return 1; }
  unsigned int (*f)(void) = (unsigned int (*)(void))dlsym(h, "e");
  if (!f) return 3;
  unsigned int r = f();
  printf("r=%lld\n", (long long)r);
  if ((long long)(r) != 4000000021LL) { puts("FALSCH"); return 2; }
  puts("RICHTIG");
  return 0;
}
C
(cd "$T" && "$LYXC" --target=riscv64 --std-path="$ROOT" --shared abi.lyx -o liblyx.so >lyxc.log 2>&1) ||
  { echo "FAIL riscv --shared uebersetzt nicht"; cat "$T/lyxc.log"; exit 1; }
# -O1 ist der Schalter: bei -O0 faellt der Vergleich ohne Sign-Erweiterung aus
$CC -O1 -w "$T/host.c" -o "$T/host" -ldl || { echo "FAIL C-Gegenstelle uebersetzt nicht"; exit 1; }
(cd "$T" && ulimit -c 0; timeout 60 $QEMU_RISCV64 -L /usr/riscv64-linux-gnu ./host >out 2>&1); rc=$?
if [ $rc = 0 ] && grep -qx RICHTIG "$T/out"; then echo "PASS riscv64: @export uint32 sign-erweitert"
else echo "FAIL riscv64 rc=$rc: $(tr '\n' ' ' < "$T/out")"; FAIL=1; fi
exit $FAIL
