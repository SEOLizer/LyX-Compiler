#!/usr/bin/env bash
# tests/direkter_import_4090_test.sh -- #4090: exportieren zwei Units dieselbe Funktion und
# importiert das Programm nur eine selbst, gewinnt diese; die andere Seite behaelt ihre.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"; . "$ROOT/tests/lib/qemu.sh"; . "$ROOT/tests/lib/ir_ziele.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
mkdir -p "$TMP/u"; cd "$TMP" || exit 1
printf '%s\n' 'unit u.a;' 'pub fn f(): int64 { return 1; }' 'pub fn ga(): int64 { return f(); }' > u/a.lyx
printf '%s\n' 'unit u.c;' 'pub fn f(): int64 { return 3; }' > u/c.lyx
printf '%s\n' 'unit u.b;' 'import u.c;' 'pub fn gb(): int64 { return f() * 10; }' > u/b.lyx
printf '%s\n' 'unit u.d;' 'pub fn f(x: int64): int64 { return x; }' > u/d.lyx
printf '%s\n' 'unit u.e;' 'import u.d;' 'pub fn ge(): int64 { return f(7); }' > u/e.lyx
lauf() {   # $1 Name, $2 Quelle, $3 Soll
  local f="$TMP/$2" a q o
  for a in x86 arm64 riscv64; do
    rm -f p
    if [ $a = x86 ]; then "$LYXC" "$f" --std-path="$ROOT" -o p > log 2>&1; q=""
    else "$LYXC" "$f" --std-path="$ROOT" --target=$a -o p > log 2>&1; [ $a = arm64 ] && q="$QEMU_ARM64" || q="$QEMU_RISCV64"; fi
    o="$([ -x p ] && $q ./p 2>&1 | tr '\n' ' ')"
    [ "$o" = "$3 " ] && pass "$a: $1" || fail "$a: $1 -- [$o] statt [$3] $(grep -m1 error log)"
  done
}
M='fn main(): int64 { PrintLn(f()); PrintLn(ga()); PrintLn(gb()); return 0; }'
printf '%s\n' 'import u.a;' 'import u.b;' "$M" > m1.lyx; lauf "direkt vor durchgereicht" m1.lyx "1 1 30"
printf '%s\n' 'import u.b;' 'import u.a;' "$M" > m2.lyx; lauf "Reihenfolge egal" m2.lyx "1 1 30"
printf '%s\n' 'import src.std.alloc;' 'import std.string;' 'fn main(): int64 { var p: int64 := alloc(8); poke64(p, 5); PrintLn(peek64(p)); free(p, 8); PrintLn(StrLen(StrConcat("ab"c, "cd"c))); return 0; }' > al.lyx
lauf "src.std.alloc neben std.string" al.lyx "5 4"
nein() { rm -f p; "$LYXC" "$TMP/$2" --std-path="$ROOT" -o p > log 2>&1; [ ! -x p ] && grep -q "mehrdeutiges Symbol" log && pass "$1" || fail "$1: $(grep -m1 error log)"; }
printf '%s\n' 'import u.a;' 'import u.c;' 'fn main(): int64 { return f(); }' > n1.lyx; nein "beide direkt bleibt mehrdeutig" n1.lyx
printf '%s\n' 'import u.a;' 'import u.e;' 'fn main(): int64 { return f(); }' > n2.lyx; nein "verschiedene Signaturen bleiben mehrdeutig" n2.lyx
printf '%s\n' 'unit u.g;' 'pub fn f(): int64 { return 5; }' > u/g.lyx
printf '%s\n' 'unit u.h;' 'import u.g;' 'pub fn gh(): int64 { return f(); }' > u/h.lyx
for o in 'u.a u.b u.h' 'u.b u.a u.h' 'u.b u.h u.a'; do { for i in $o; do echo "import $i;"; done; echo 'fn main(): int64 { return gb() + gh(); }'; } > n3.lyx; nein "zwei Verlierer ($o)" n3.lyx; done
printf '%s\n' 'import u.a;' 'import u.b;' 'fn h(f: fn(): int64): int64 { return f(); }' 'fn main(): int64 { return h(gb); }' > n4.lyx; nein "Parameter verdeckt den Namen" n4.lyx
echo "Summary: $FAIL FAIL"; [ $FAIL = 0 ]
