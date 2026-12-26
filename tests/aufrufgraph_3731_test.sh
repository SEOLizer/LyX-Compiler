#!/usr/bin/env bash
# tests/aufrufgraph_3731_test.sh -- #3731: Huelle je Vertragsfunktion mit
# offenen Kanten (LYX-PERF-003 nennt die erste). Sichtbar ueber @performance.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
lauf() { printf '%s\n' "$1" > "$TMP/c.lyx"; "$LYXC" --std-path="$ROOT" -I "$TMP" "$TMP/c.lyx" -o "$TMP/c" > "$TMP/log" 2>&1; }

V='@performance(max_stack: 4096)'
M='fn main(): int64 { return f(); }'
offen() { # name, programm, erwarteter Teil der ersten offenen Kante
  lauf "$2"
  if grep -F 'LYX-PERF-003' "$TMP/log" | grep -qF -- "$3"; then ok
  else no "$1" "$(grep -m3 -E 'PERF|error' "$TMP/log")"; fi
}
zu() { # name, programm: Graph vollstaendig -> kein LYX-PERF-003
  lauf "$2"
  if grep -q 'LYX-PERF-001.*noch nicht' "$TMP/log" && ! grep -q 'LYX-PERF-003' "$TMP/log"; then ok
  else no "$1" "$(grep -m3 -E 'PERF|error' "$TMP/log")"; fi
}

offen "verdeckter Helfer mit FFI" "@cap(system.exit) extern fn getpid(): int32 link \"libc.so.6\";
fn h2(): int64 { return getpid() as int64; }
fn h1(): int64 { return h2(); }
$V fn f(): int64 { return h1(); }
$M" "extern-Aufruf (FFI) 'getpid' in h2"
offen "direkte Rekursion" "$V fn f(): int64 { if (1 > 2) { return f(); } return 0; }
$M" "Rekursion ueber f"
offen "indirekte Rekursion" "fn a(n: int64): int64 { if (n > 0) { return b(n - 1); } return 0; }
fn b(n: int64): int64 { return a(n); }
$V fn f(): int64 { return a(3); }
$M" "Rekursion ueber"
offen "Funktionszeiger" "fn g(): int64 { return 1; }
$V fn f(): int64 { var p: fn(): int64 := g; return p(); }
$M" "Funktionszeiger/Callback 'p' in f"
offen "virtueller Aufruf" "type K = class { virtual fn w(): int64 { return 1; } };
$V fn f(): int64 { var k: K := new K(); return k.w(); }
$M" "virtueller oder Interface-Aufruf 'w'"
offen "Assembler" "fn h() { asm { nop; } }
$V fn f(): int64 { h(); return 0; }
$M" "Inline-Assembler in h"
offen "geschachtelte Funktion" "$V fn f(): int64 { fn g(): int64 { return 1; } return g(); }
$M" "Ziel ohne Zusammenfassung"
offen "Methode mit FFI" "@cap(system.exit) extern fn getpid(): int32 link \"libc.so.6\";
type K = class { fn m(): int64 { return getpid() as int64; } };
$V fn f(): int64 { var k: K := new K(); return k.m(); }
$M" "extern-Aufruf (FFI) 'getpid' in m"
offen "Konstruktor mit FFI" "@cap(system.exit) extern fn getpid(): int32 link \"libc.so.6\";
type K = class { x: int64; fn Create() { self.x := getpid() as int64; } };
$V fn f(): int64 { var k: K := new K(); return k.x; }
$M" "getpid"
printf 'unit u;\n@cap(system.exit) extern fn getpid(): int32 link "libc.so.6";\npub fn w(): int64 { return getpid() as int64; }\n' > "$TMP/u.lyx"
offen "FFI in importierter Unit" "import u;
$V fn f(): int64 { return w(); }
$M" "extern-Aufruf (FFI) 'getpid' in w"

offen "Property-Leser mit FFI" "@cap(system.exit) extern fn getpid(): int32 link \"libc.so.6\";
type K = class { x: int64; fn GetX(): int64 { return getpid() as int64; } property v: int64 read GetX; };
$V fn f(): int64 { var k: K := new K(); return k.v; }
$M" "'getpid' in GetX"
offen "Interface-Aufruf" "type I = interface { fn w(): int64; };
type K = class implements I { fn w(): int64 { return 1; } };
$V fn f(): int64 { var k: I := new K(); return k.w(); }
$M" "Interface-Aufruf 'w' in f"

zu "bekannter Graph" "fn h2(x: int64): int64 { return x + 1; }
fn h1(x: int64): int64 { return h2(x) + h2(x); }
type K = class { x: int64; fn m(): int64 { return h1(self.x); } };
$V fn f(): int64 { var k: K := new K(); return k.m(); }
$M"
# FFI und Rekursion AUSSERHALB der Huelle zaehlen nicht
zu "offene Kante ausserhalb" "@cap(system.exit) extern fn getpid(): int32 link \"libc.so.6\";
fn fern(): int64 { return (getpid() as int64) + main(); }
$V fn f(): int64 { return 1; }
fn main(): int64 { return f() + fern(); }"
# nur genannt, nicht gerufen: kein Zyklus
zu "Name ohne Aufruf" "$V fn f(): int64 { var main2: int64 := 0; return main2; }
$M"
# auch eine von main unerreichbare Vertragsfunktion wird bilanziert
offen "unerreichbar" "@cap(system.exit) extern fn getpid(): int32 link \"libc.so.6\";
$V fn f(): int64 { return getpid() as int64; }
fn main(): int64 { return 0; }" "getpid"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
