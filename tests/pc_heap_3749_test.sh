#!/usr/bin/env bash
# tests/pc_heap_3749_test.sh -- #3749: max_heap > 0, kumulierte Nutzbytes.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
# pruefe <name> <grenze> <erwartet: pass|FAIL-Muster> <Programmrumpf>
pruefe() {
  printf 'import std.alloc;\n%s\n' "${4//LIMIT/$2}" > p.lyx; rm -f p
  timeout 120 "$LYXC" --std-path="$ROOT" -I . p.lyx -o p > log 2>&1; rc=$?
  if [ "$3" = pass ]; then
    [ $rc = 0 ] && ok || no "$1" "$(grep -m2 LYX log)"
  else
    [ $rc != 0 ] && [ ! -f p ] && grep -q -- "$3" log && ok || no "$1" "rc=$rc $(grep -m2 LYX log)"
  fi
}
M='fn main(): int64 { return f(1) * 0; }'
C='@performance(max_heap: LIMIT)'

# zweimal 80 mit Freigabe: 160, Limit genau erreicht besteht
Z="$C
fn f(n: int64): int64 { var a: int64 := alloc(80); poke64(a, n); free(a, 80); var b: int64 := alloc(80); poke64(b, n); return peek64(b); }
$M"
pruefe "100 verletzt" 100 'LYX-PERF-002.*Bedarf 160 B (um 60 B)$' "$Z"
pruefe "160 genau" 160 pass "$Z"
pruefe "ein Byte darueber" 159 'um 1 B' "$Z"

# Zweig: Maximum (80 oder 100), Schleife: Schranke mal Rumpf
V="$C
fn f(n: int64): int64 { var s: int64 := 0; if (n > 0) { s := alloc(80); } else { s := alloc(100); } return s * 0; }
$M"
pruefe "if nimmt Maximum" 100 pass "$V"
pruefe "if Maximum darunter" 99 'obere Schranke, Status UNPROVEN' "$V"
S="$C
fn f(n: int64): int64 { var s: int64 := 0; for i := 0 to 3 do { s := alloc(10); } return s * 0; }
$M"
pruefe "Schleife 4x10" 40 pass "$S"
pruefe "Schleife 4x10 minus 1" 39 'Bedarf 40 B' "$S"

# Helfer zaehlt mit, lokales Heapfeld zaehlt, Rahmenfeld nicht
H="fn h(): int64 { return alloc(30); }
$C
fn f(n: int64): int64 { var a: int64 := h(); var b: int64 := h(); return (a + b) * 0; }
$M"
pruefe "Helfer zweimal" 60 pass "$H"
pruefe "Helfer zweimal minus 1" 59 'Bedarf 60 B' "$H"
pruefe "Heapfeld" 4000 'Bedarf 4096 B' "$C
fn f(n: int64): int64 { var a: int64[512]; a[0] := n; return a[0] - n; }
$M"
pruefe "mmap literal" 4096 pass "$C
fn f(n: int64): int64 { var p: int64 := mmap(0, 4096, 3, 34, 0 - 1, 0); return p * 0; }
$M"
pruefe "ganz ohne Anforderung" 1 pass "$C
fn f(n: int64): int64 { var v: [4]int64; v[0] := n; return v[0]; }
$M"

# unbekannt ist nie PASS
pruefe "variable Groesse" 100000 'LYX-PERF-003.*nicht konstant' "$C
fn f(n: int64): int64 { return alloc(n) * 0; }
$M"
pruefe "Rekursion" 100000 'LYX-PERF-003' "$C
fn f(n: int64): int64 { var a: int64 := alloc(8); if (n > 5) { return f(n - 1); } return a * 0; }
$M"
pruefe "Schleife offen" 100000 'LYX-PERF-003.*ohne Schranke' "$C
fn f(n: int64): int64 { var i: int64 := 0; var s: int64 := 0; while (i < n) { s := alloc(8); i := i + 1; } return s * 0; }
$M"
pruefe "Zeichenkette" 100000 'LYX-PERF-003' "$C
fn f(n: int64): int64 { var t: pchar := StrConcat(\"a\"c, \"b\"c); var a: int64 := alloc(8); return StrLen(t) + a * 0; }
$M"

# geschachtelte Funktion verdeckt eine obere: nie die falsche zaehlen
pruefe "verdeckte Funktion" 10 'LYX-PERF-003.*ohne Zuordnung' "fn h(): int64 { return 0; }
$C
fn f(n: int64): int64 { fn h(): int64 { return alloc(80) * 0; } return h() + n * 0; }
fn main(): int64 { return f(1) + h(); }"
# zwei Instanzen einer generischen Vertragsfunktion
G='@performance(max_heap: LIMIT)
fn h<T>(x: T): int64 { var a: T[600]; a[0] := x; return a[0] as int64; }
fn main(): int64 { return h<int16>(1 as int16) + h<int64>(1) - 2; }'
pruefe "generisch zwei Groessen" 4800 pass "$G"
pruefe "generisch darunter" 4799 'LYX-PERF-002' "$G"

# max_heap: 0 unveraendert
pruefe "0 verletzt" 0 'max_heap 0 verletzt' "$Z"
# #4136: eine private gleichnamige Funktion einer fremden Unit ist nicht das Ziel;
# gleichnamige Methoden zweier Klassen bleiben unbekannt (nie PASS).
mkdir -p u
printf 'unit u.a;\nimport std.alloc;\nfn helfer(): int64 { return alloc(80) * 0; }\npub fn x(): int64 { return helfer(); }\n' > u/a.lyx
N="import u.a;
fn helfer(): int64 { return alloc(200) * 0; }
$C
fn f(n: int64): int64 { return helfer() + n * 0; }
fn main(): int64 { return f(1) + x(); }"
pruefe "fremde private gleichnamig: eigene zaehlt" 200 pass "$N"
pruefe "fremde private gleichnamig: darunter" 100 'LYX-PERF-002.*Bedarf 200 B' "$N"
K="type A = class { fn w(): int64 { return alloc(80) * 0; } };
type B = class { fn w(): int64 { return 0; } };
$C
fn f(n: int64): int64 { var a: A := new A(); var b: B := new B(); return b.w() + n * 0; }
fn main(): int64 { return f(1); }"
pruefe "gleichnamige Methoden" 10000 'LYX-PERF-003' "$K"
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
