#!/usr/bin/env bash
# #3511: Tupelrueckgabe einer IMPORTIERTEN generischen Funktion -- die
# Elementtypen kommen aus den Typargumenten (f64 rechnete sonst auf Bitmustern).
# Dazu #3518: die neuen Linux-Syscalls bleiben auf windows-arm64 laut.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
[ -n "$QEMU_ARM64" ] && [ -n "$QEMU_RISCV64" ] || { echo "FAIL qemu: arm64 und riscv64 werden gebraucht"; exit 1; }
printf 'unit lib;\npub fn two<T>(a: T): (T, T) { return (a, a + 1); }\n' > "$TMP/lib.lyx"
printf 'unit main;\nimport lib;\nfn main(): int64 { var a, b := two<f64>(1.5); PrintLn(a); var s: f64 := a + b; PrintLn(s); return 0; }\n' > "$TMP/m.lyx"
soll="$(printf '1.500000\n4.000000')"
for ziel in x86 arm64 riscv; do
  emu=""; t=""
  [ $ziel = arm64 ] && { emu="$QEMU_ARM64"; t=--target=arm64; }
  [ $ziel = riscv ] && { emu="$QEMU_RISCV64"; t=--target=riscv; }
  if (cd "$TMP" && "$LYXC" --std-path="$ROOT" -I "$TMP" $t m.lyx -o p) >"$TMP/bau.log" 2>&1 &&
     [ "$(ulimit -v 4000000; timeout 20 $emu "$TMP/p")" = "$soll" ]; then echo "PASS $ziel"
  else echo "FAIL $ziel: $(grep -m1 -i 'error\|lyxc:' "$TMP/bau.log")"; FAIL=1; fi
done
printf 'fn main(): int64 { var x: int64 := sys_dup(1); return 0; }\n' > "$TMP/d.lyx"
if "$LYXC" --std-path="$ROOT" --target=windows-arm64 "$TMP/d.lyx" -o "$TMP/d" >"$TMP/bau.log" 2>&1; then
  echo "FAIL windows-arm64: sys_dup uebersetzt still"; FAIL=1
else echo "PASS windows-arm64 weist sys_dup ab"; fi
exit $FAIL
