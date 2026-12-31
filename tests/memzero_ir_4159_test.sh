#!/usr/bin/env bash
# #4159: MemZero fehlte im IR-Weg. Gemessen: Wirkung (genau len Bytes null,
# Nachbarn bleiben), Rueckgabe = Zielzeiger (#1842), len 0.
set -u
cd "$(dirname "$0")/.." || exit 1
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAIL=0; PASS=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$T/mz.lyx" <<'LYX'
import std.alloc;

fn main(): int64 {
  var p: int64 := alloc(64);
  var i: int64 := 0;
  while i < 64 { poke8(p + i, 7); i := i + 1; }
  var r: int64 := MemZero(p + 8, 16);
  MemZero(p + 40, 0);
  var s: int64 := 0;
  i := 0;
  while i < 64 { s := s + peek8(p + i); i := i + 1; }
  PrintLn(s);
  PrintLn(peek8(p + 7) + peek8(p + 8) * 100 + peek8(p + 23) * 1000 + peek8(p + 24) * 10000);
  PrintLn(r - p);
  return 0;
}
LYX
SOLL=$(printf '336\n70007\n8')

lauf() {   # $1 Ziel, $2 Emulator
  if ! "$LYXC" "$T/mz.lyx" --std-path="$REPO" --target="$1" -o "$T/mz_$1" > "$T/$1.log" 2>&1; then
    bad "$1 uebersetzt"; grep -v '^ ' "$T/$1.log" | head -5; return
  fi
  local out; out=$( ulimit -c 0; ${2:-} "$T/mz_$1" 2>&1 )
  [ "$out" = "$SOLL" ] && ok "$1" || bad "$1: '$out'"
}
lauf x86_64
[ -n "$QEMU_ARM64" ] && lauf arm64 "$QEMU_ARM64" || echo "SKIP arm64"
[ -n "$QEMU_RISCV64" ] && lauf riscv64 "$QEMU_RISCV64" || echo "SKIP riscv64"
# lyxos laeuft hier nicht (Kernel noetig): nur die Uebersetzung.
"$LYXC" "$T/mz.lyx" --std-path="$REPO" --target=lyxos -o "$T/mz_lyxos" > "$T/lyxos.log" 2>&1 \
  && ok "lyxos uebersetzt" || bad "lyxos uebersetzt"
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
