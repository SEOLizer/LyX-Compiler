#!/usr/bin/env bash
# tests/new_klassen_frei_3527_test.sh -- #3527: die von `new K[n]` angelegten
# Elementobjekte gehen mit dem Array zurueck, wenn nur `a[i].f` vorkommt.
# Gegenseite: ein Element, das als Wert entkommt oder von aussen kommt, bleibt.
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
PASS=0; FAIL=0
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
cat > "$T/kn.lyx" <<'EOL'
import std.io;
type K = class { a: int64; fn m(): int64 { return self.a; } };
type N = class { a: int64; b: int64; fn m(): int64 { return 0; } };
fn f(i: int64): int64 { var x: K[] := new K[4]; x[0].a := i; x[3].a := 1; var y: N[] := new N[2]; y[1].b := 2; return x[0].a + x[3].a + y[1].b; }
fn flucht(v: int64): K { var x: K[] := new K[2]; x[1].a := v; var k: K := x[1]; return k; }
fn fremd(o: K): int64 { var x: K[] := new K[2]; x[0] := o; return x[0].a; }
fn main(): int64 {
  var s: int64 := 0; for i := 1 to 300000 { s := s + f(i); } PrintLn(s);
  var p: K := flucht(5); var q: K := flucht(6); var o: K := new K(); o.a := 9; var t: int64 := fremd(o); var r: K := new K(); r.a := 1;
  var a: int64 := p.a; PrintLn(a); a := q.a; PrintLn(a); a := o.a; PrintLn(a);
  return 0;
}
EOL
# qemu selbst belegt rund 7 MB; ohne die Freigabe waren es ueber 30 MB.
for z in x86_64: arm64:${QEMU_ARM64:-fehlt} riscv64:${QEMU_RISCV64:-fehlt}; do
    q=${z#*:}; z=${z%:*}; opt=
    [ -n "$q" ] && { command -v $q >/dev/null || { echo "SKIP $z: $q fehlt"; continue; }; opt=--target=$z; }
    rm -f "$T/p"
    "$LYXC" --std-path=. $opt "$T/kn.lyx" -o "$T/p" >"$T/log" 2>&1 || { echo "FAIL $z Bau: $(grep -m1 -i error "$T/log")"; FAIL=$((FAIL+1)); continue; }
    aus="$(timeout 100 /usr/bin/time -o "$T/rss" -f %M $q "$T/p" 2>&1)"; rc=$?; aus=$(echo $aus); rss=$(tail -1 "$T/rss")
    if [ "$aus" = "45001050000 5 6 9" ] && [ $rc -eq 0 ] && [ "$rss" -lt 16000 ]; then PASS=$((PASS+1))
    else echo "FAIL $z: rc=$rc '$aus' ${rss}kB"; FAIL=$((FAIL+1)); fi
done
echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
