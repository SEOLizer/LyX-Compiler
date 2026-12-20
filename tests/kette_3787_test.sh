#!/usr/bin/env bash
# tests/kette_3787_test.sh — #3787: lange Methodenketten uebersetzen linear.
# Vor dem Fix: x86-64 brauchte fuer 6400 Glieder ueber 8 GB, arm64/riscv64 fuer
# 12800 Glieder 25 s. Gemessen wird unter Speicher- und Zeitdeckel, dazu der Wert.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$ROOT/tests/lib/qemu.sh" 2>/dev/null
FAIL=0
ulimit -c 0
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
N=12800   # 12800 % 256 = 0, darum +7
{ echo 'type K = struct { v: int64; fn M(): K { var r: K; r.v := self.v + 1; return r; } };'
  echo 'fn main(): int64 { var a: K; a.v := 7;'
  printf 'var b: int64 := a'; printf '.M()%.0s' $(seq $N); echo '.v;'
  echo 'if (b != 12807) { return 1; } return 0; }'; } > "$T/k.lyx"
for t in x86_64 arm64 riscv64; do
  zt=""; [ "$t" != x86_64 ] && zt="--target=$t"
  if ! (ulimit -v 1000000; timeout 8 "$LYXC" "$T/k.lyx" $zt --std-path="$ROOT" -o "$T/k.$t") >"$T/log" 2>&1; then
    echo "FAIL $t: Uebersetzung sprengt 1 GB / 8 s"; FAIL=1; continue
  fi
  case $t in x86_64) run="" ;; arm64) run="${QEMU_ARM64:-false}" ;; riscv64) run="${QEMU_RISCV64:-false}" ;; esac
  if [ -n "$run" ] && ! command -v $run >/dev/null; then echo "SKIP $t: $run fehlt"; continue; fi
  $run "$T/k.$t"; rc=$?
  if [ $rc -eq 0 ]; then echo "PASS $t"; else echo "FAIL $t: rc=$rc"; FAIL=1; fi
done
exit $FAIL
