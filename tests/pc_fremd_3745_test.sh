#!/usr/bin/env bash
# tests/pc_fremd_3745_test.sh -- #3745: max_stack und max_code_size am fertigen
# arm64-/riscv64-Code: Grenze = Messwert besteht, Messwert-1 faellt, alles
# Unbelegbare faellt, das angenommene Programm laeuft unter qemu.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0; N=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
M='fn main(): int64 { PrintInt(f(20)); return 0; }'
G='fn g(x: int64): int64 { var a: [4]int64; a[0] := x; return a[0] * 2; }'
F='fn f(x: int64): int64 { return g(x) + g(x + 1); }'

# bau <ziel> <quelle>: uebersetzt in ein neues Abbild $X, Protokoll log
bau() {
  N=$((N+1)); X="x$N"
  printf '%s\n' "$2" > "p$N.lyx"
  timeout 120 "$LYXC" --std-path="$ROOT" --target="$1" "p$N.lyx" -o "$X" --explain-performance > log 2>&1
}
# wert <art>: Messwert aus --explain-performance
wert() { sed -n "s/^performance: f $1 Wert \([0-9]*\) B.*/\1/p" log | head -1; }
# nein <name> <ziel> <code> <quelle>: kein Abbild, Meldung <code>
nein() {
  bau "$2" "$4"; rc=$?
  [ $rc != 0 ] && [ ! -e "$X" ] && grep -q "$3" log && ok || no "$2 $1" "rc=$rc $(grep -m2 -E 'LYX|rror' log)"
}

for z in arm64 riscv64; do
  q=$QEMU_ARM64; [ $z = riscv64 ] && q=$QEMU_RISCV64
  for art in max_stack max_code_size; do
    bau $z "$G
@performance($art: 100000)
$F
$M"; w="$(wert $art)"
    [ -n "$w" ] && [ "$w" -gt 0 ] && ok || { no "$z $art Messwert" "$(grep -m3 -E 'LYX|rror' log)"; continue; }
    bau $z "$G
@performance($art: $w)
$F
$M" && ok || no "$z $art = Messwert" "$(grep -m2 LYX log)"
    if command -v $q >/dev/null; then
      [ "$(timeout 20 $q ./$X)" = 82 ] && ok || no "$z Lauf" "Ausgabe falsch"
    else echo "HINWEIS: $q fehlt"; fi
    nein "$art Messwert-1" $z LYX-PERF-002 "$G
@performance($art: $((w - 1)))
$F
$M"
  done
  # Grosser Rahmen (riscv: ueber 2048 Byte, Abzug ueber Register). Arrays
  # liegen auf dem IR-Weg auf dem Heap, deshalb viele einzelne Variablen.
  viele="$(i=0; while [ $i -lt 320 ]; do printf 'var v%d: int64 := x + %d; ' $i $i; i=$((i+1)); done)"
  bau $z "@performance(max_stack: 100000)
fn f(x: int64): int64 { $viele return v319 + 43; }
$M"; w="$(wert max_stack)"
  [ -n "$w" ] && [ "$w" -ge 2560 ] && ok || no "$z grosser Rahmen" "w=$w $(grep -m2 LYX log)"
  if [ -n "$w" ]; then
    nein "grosser Rahmen -1" $z LYX-PERF-002 "@performance(max_stack: $((w - 1)))
fn f(x: int64): int64 { $viele return v319 + 43; }
$M"
  fi
  nein "Rekursion" $z LYX-PERF-003 "@performance(max_stack: 100000)
fn f(x: int64): int64 { if (x > 0) { return f(x - 1); } return 0; }
$M"
  nein "Funktionszeiger" $z LYX-PERF "$G
@performance(max_stack: 100000)
fn f(x: int64): int64 { var p: fn(int64): int64 := g; return p(x); }
$M"
  nein "extern" $z LYX-PERF "extern fn strlen(s: pchar): int64 link \"libc.so.6\";
@performance(max_stack: 100000)
fn f(x: int64): int64 { return strlen(\"abcd\"c) + x; }
$M"
  nein "local ohne Rumpf im Abbild" $z LYX-PERF "@performance(scope: \"local\", max_code_size: 100000)
fn tot(x: int64): int64 { return x; }
fn f(x: int64): int64 { return x; }
$M"
  for art in max_heap:\ 0 max_rodata:\ 100 max_cycles:\ 100 target_cycles:\ 100; do
    nein "$art" $z LYX-PERF-001 "@performance($art)
$F
$G
$M"
  done
done

# Unabhaengige Gegenprobe: qemu schreibt nach jedem Befehl den Stapelzeiger.
# Vertrag an main, gemessen wird (erster sp) - (kleinster sp) <= Schranke.
H='fn h(a: int64, b: int64, c: int64, d: int64, e: int64, f: int64, g: int64, i: int64, k: int64, l: int64): int64 { return a+b+c+d+e+f+g+i+k+l; }'
viele="$(i=0; while [ $i -lt 320 ]; do printf 'var v%d: int64 := %d; ' $i $i; i=$((i+1)); done)"
for z in arm64 riscv64; do
  q=$QEMU_ARM64; re=' SP=[0-9a-f]+'; [ $z = riscv64 ] && { q=$QEMU_RISCV64; re='x2/sp +[0-9a-f]+'; }
  [ -n "$q" ] || { echo "HINWEIS: qemu fehlt, keine Gegenprobe $z"; continue; }
  for fall in "blatt|return 0;|" "kette|return g(1) - 39;|$H fn g(x: int64): int64 { var v: int64 := x + 1; return h(x,1,2,3,4,5,6,7,8,v); }" "rahmen|$viele return v319 - 319;|"; do
    IFS='|' read -r name rumpf vor <<<"$fall"
    bau $z "$vor
@performance(max_stack: 100000)
fn main(): int64 { $rumpf }"
    s="$(sed -n 's/^performance: main max_stack Wert \([0-9]*\) B.*/\1/p' log)"
    timeout 60 $q -one-insn-per-tb -d cpu,nochain -D "$X.trace" "./$X"; rc=$?
    erst=""; min=""
    for h in $(grep -oE "$re" "$X.trace" | grep -oE '[0-9a-f]+$'); do
      v=$((16#$h)); [ -z "$erst" ] && { erst=$v; min=$v; }; [ $v -lt $min ] && min=$v
    done
    m=$((erst - min))
    echo "  $z $name: Schranke ${s:-?} B, unter qemu gemessen $m B"
    [ $rc = 0 ] && [ -n "$s" ] && [ $m -gt 0 ] && [ $m -le "$s" ] && ok || no "$z Gegenprobe $name" "rc=$rc Schranke=$s gemessen=$m"
  done
done

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
