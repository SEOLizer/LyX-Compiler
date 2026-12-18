#!/usr/bin/env bash
# tests/struct_kopie_frei_3527_test.sh -- #3527, IR-Weg (arm64, riscv64): die Quelle
# von `var q: S := p` ist keine Flucht (die Kopie beim Aufrufer wird frei), und
# `var q: T;` im Generic bekommt Speicher (vorher SIGSEGV).
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
PASS=0; FAIL=0
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null

cat > "$T/cp.lyx" <<'EOL'
import std.io;
struct E { a: int64; b: int64; c: int64; }
fn id(p: E): int64 { var q: E := p; return q.a; } fn main(): int64 { var s: int64 := 0; var e: E; e.a := 1; for i := 1 to 300000 { s := s + id(e); } PrintLn(s); return 0; }
EOL

cat > "$T/thr2.lyx" <<'EOL'
import std.io;
struct E { a: int64; b: int64; c: int64; }
fn f(i: int64) { var src: E; src.a := 1; var x: E := src; throw i; } fn main(): int64 { var s: int64 := 0; for i := 1 to 300000 { try { f(i); } catch (v: int64) { s := s + 1; } } PrintLn(s); return 0; }
EOL

cat > "$T/gen2.lyx" <<'EOL'
import std.io;
struct E { a: int64; b: int64; c: int64; }
fn id<T>(i: int64): int64 { var q: T; q.a := i; return q.a; } fn main(): int64 { var s: int64 := 0; for i := 1 to 300000 { s := s + id<E>(1); } PrintLn(s); return 0; }
EOL

for z in arm64:${QEMU_ARM64:-fehlt} riscv64:${QEMU_RISCV64:-fehlt}; do
    q=${z#*:}; z=${z%:*}
    command -v $q >/dev/null || { echo "SKIP $z: $q fehlt"; continue; }
    for n in cp thr2 gen2; do
        rm -f "$T/p"
        "$LYXC" --std-path=. --target=$z "$T/$n.lyx" -o "$T/p" >"$T/log" 2>&1 || { echo "FAIL $z $n Bau: $(grep -m1 -i error "$T/log")"; FAIL=$((FAIL+1)); continue; }
        aus="$(timeout 60 /usr/bin/time -o "$T/rss" -f %M $q "$T/p" 2>&1)"; rc=$?; rss=$(tail -1 "$T/rss")
        if [ "$aus" = "300000" ] && [ $rc -eq 0 ] && [ "$rss" -lt 12000 ]; then PASS=$((PASS+1))
        else echo "FAIL $z $n: rc=$rc '$aus' ${rss}kB"; FAIL=$((FAIL+1)); fi
    done
done
echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
