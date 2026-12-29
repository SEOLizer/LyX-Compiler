#!/usr/bin/env bash
# #4146: src.std.fs.FileModTime las Versatz 80 (st_atim.tv_nsec) statt 88
# (st_mtim.tv_sec). atime und mtime bekommen verschiedene Sekunden UND
# Nanosekunden, damit jedes Nachbarfeld auffaellt.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0

cat > "$TMP/z.lyx" <<'LYX'
import src.std.fs;
fn main(): int64 {
  if (FileAccessTime("probe.dat"c) != 100) { return 1; }
  if (FileModTime("probe.dat"c) != 200) { return 2; }
  if (FileAccessTime("probe2.dat"c) != 500) { return 3; }
  if (FileModTime("probe2.dat"c) != 300) { return 4; }
  return 0;
}
LYX
: > "$TMP/probe.dat"; : > "$TMP/probe2.dat"
touch -a -d "@100.123456789" "$TMP/probe.dat";  touch -m -d "@200.987654321" "$TMP/probe.dat"
touch -a -d "@500.000000777" "$TMP/probe2.dat"; touch -m -d "@300.000000555" "$TMP/probe2.dat"

FEHL=0
for ziel in x86_64 arm64 riscv64; do
  flag=(); lauf=()
  if [ "$ziel" != x86_64 ]; then
    q="${QEMU_ARM64:-fehlt_arm64}"; [ "$ziel" = riscv64 ] && q="${QEMU_RISCV64:-fehlt_riscv64}"
    command -v "$q" >/dev/null || { echo "SKIP $ziel ($q fehlt)"; continue; }
    flag=(--target="$ziel"); lauf=("$q")
  fi
  if ! ( cd "$ROOT" && "$LYXC" --std-path="$ROOT" "${flag[@]}" "$TMP/z.lyx" -o "$TMP/z_$ziel" ) > "$TMP/bau.log" 2>&1; then
    echo "FAIL $ziel Uebersetzung"; tail -5 "$TMP/bau.log"; FEHL=1; continue
  fi
  ( cd "$TMP" && timeout 60 "${lauf[@]}" "./z_$ziel" ); rc=$?
  if [ "$rc" = 0 ]; then echo "PASS $ziel"; else echo "FAIL $ziel rc=$rc"; FEHL=1; fi
done
exit $FEHL
