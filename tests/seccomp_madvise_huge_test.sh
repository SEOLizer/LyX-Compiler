#!/bin/bash
# std.alloc gibt ab APOOL_HUGE_MIN madvise(MADV_HUGEPAGE). Mit @capabilities
# ohne memory.mmap starb das Programm daran (SIGSYS). Gegenseite: jeder andere
# Hinweis bleibt ohne memory.mmap gesperrt.
set -u
cd "$(dirname "$0")/.." || exit 1
LYXC=${LYXC:-./lyxc}
_g="tests/lib/lyxc_guard.sh"; . "$_g"   # #1294
T=$(mktemp -d)
F=0

lauf() { # name, rumpf, erwartete rc
  cat > "$T/p.lyx" <<EOF
unit p;
@capabilities([system.memory.heap])
import std.alloc;
fn main(): int64 {
$2
}
EOF
  if ! timeout 120 "$LYXC" --std-path=. "$T/p.lyx" -o "$T/p" >"$T/log" 2>&1; then
    echo "FAIL $1: Uebersetzung"; tail -5 "$T/log"; F=$((F+1)); return
  fi
  timeout 10 "$T/p" >/dev/null 2>&1; rc=$?
  if [ "$rc" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: rc=$rc, erwartet $3"; F=$((F+1)); fi
}

lauf "Riesenseiten-Block" '  AllocChunkSetzen(4194304);
  var p: int64 := alloc(16);
  if (p == 0) { return 2; }
  poke64(p, 7);
  return peek64(p);' 7
lauf "anderer Hinweis bleibt gesperrt" '  var p: int64 := alloc(8192);
  var r: int64 := sys_madvise(p, 4096, 4);
  return 0;' 159

echo "seccomp_madvise_huge: $F FAIL"
[ "$F" -eq 0 ]
