#!/usr/bin/env bash
# tests/struct_wurf_frei_3476_test.sh -- #3476: auf dem IR-Weg (arm64, riscv64) gehen
# Struct-Locals, Struct-Parameterkopien und die Nutzlast eines Struct-Wurfs am
# Blockende in die Freiliste. Vorher 16-26 MB nach 300000 Durchlaeufen. Gegenseite:
# entkommende Structs (Rueckgabe, Kopie, gefangen und behalten) behalten ihren Wert.
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
cat > "$T/thr.lyx" <<'EOL'
import std.io;
struct E { a: int64; b: int64; c: int64; }
fn f(i: int64) { var e: E; e.a := i; e.b := 2; e.c := 3; throw e; }
fn main(): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < 300000) { try { f(i); } catch (x: E) { s := s + x.a + x.c; } i := i + 1; }
  PrintLn(s); return 0;
}
EOL
cat > "$T/loc.lyx" <<'EOL'
import std.io;
struct E { a: int64; b: int64; c: int64; }
fn f(i: int64): int64 { var e: E; e.a := i; e.c := 3; return e.a + e.c; }
fn main(): int64 {
  var s: int64 := 0; var i: int64 := 0;
  while (i < 300000) { s := s + f(i); i := i + 1; }
  PrintLn(s); return 0;
}
EOL
cat > "$T/par.lyx" <<'EOL'
struct E { a: int64; b: int64; c: int64; }
fn g(p: E): int64 { p.a := p.a + 1; return p.a + p.c; }
fn main(): int64 {
  var s: int64 := 0; var e: E; e.a := 1; e.c := 3;
  for i := 1 to 300000 { s := s + g(e); var q: E := e; s := s + q.a; }
  PrintLn(s); return 0;
}
EOL
cat > "$T/esc.lyx" <<'EOL'
struct E { a: int64; b: int64; }
struct I { x: int64; }
struct O { i: I; y: int64; }
fn mk(v: int64): E { var e: E; e.a := v; return e; }
fn keep(p: E): E { var q: E := p; return q; }
fn pr(p: E): int64 { p.a := p.a * 10; return p.a; }
fn wurf(v: int64) { var e: E; e.a := v; e.b := v + 1; throw e; }
fn re(v: int64): int64 {
  try { try { wurf(v); } catch (x: E) { x.a := x.a + 100; throw x; } } catch (y: E) { var z: E; z.a := 5; return y.a + y.b + z.a; }
  return 0;
}
fn flucht(): int64 {
  var h: E;
  try { wurf(7); } catch (x: E) { h := x; }
  var s: int64 := 0;
  for i := 1 to 50 { try { wurf(i); } catch (x: E) { s := s + x.a; } var n: E; n.a := 1000 + i; s := s + n.a - 1000 - i; }
  return h.a * 10000 + s;
}
fn inner(): int64 { var o: O; o.i.x := 3; var p: I := o.i; var t: E; t.a := 2; return p.x + t.a; }
fn main(): int64 {
  var a: E := mk(1); var b: E := mk(2); PrintLn(a.a); PrintLn(b.a);
  var c: E := keep(a); var d: E := keep(b); PrintLn(c.a); PrintLn(d.a);
  PrintLn(pr(a)); PrintLn(a.a);
  var s: int64 := 0; for i := 1 to 3 { s := s + re(i); } PrintLn(s);
  PrintLn(flucht());
  PrintLn(inner());
  return 0;
}
EOL
ESC=$'1\n2\n1\n2\n10\n1\n330\n71275\n5'
for z in arm64:${QEMU_ARM64:-fehlt} riscv64:${QEMU_RISCV64:-fehlt}; do
    ziel=${z%:*}; q=${z#*:}
    command -v $q >/dev/null || { echo "SKIP $ziel: $q fehlt"; continue; }
    for n in thr:45000750000 loc:45000750000 par:1800000 esc; do
        f=${n%%:*}; soll=${n#*:}; [ "$f" = esc ] && soll=$ESC
        "$LYXC" --std-path=. --target=$ziel "$T/$f.lyx" -o "$T/$f.$ziel" > "$T/log" 2>&1 || { nok "$ziel $f Bau" "$(tail -3 "$T/log")"; continue; }
        aus="$(/usr/bin/time -o "$T/rss" -f %M $q "$T/$f.$ziel" 2>&1)"; rss=$(tail -1 "$T/rss")
        # qemu selbst belegt rund 7 MB
        [ "$aus" = "$soll" ] && [ "$rss" -lt 11000 ] && ok "$ziel $f (${rss} KB)" || nok "$ziel $f" "'$aus' ${rss} KB"
    done
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
