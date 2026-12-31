#!/usr/bin/env bash
# tests/imul_imm_links_4151_test.sh -- #4151 Schritt 5: `K * x` nimmt wie
# `x * K` die imul-Form mit Immediate. Am Erzeugnis: kein `imul rax,rbx`
# (48 0F AF C3); am Lauf: dieselben Werte, auch an den imm8-/imm32-Grenzen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: $2"; FAIL=1; }
cd "$TMP" || exit 1

# prog DATEI SEITE: je Konstante eine Funktion; SEITE = links|rechts
KONST="3 127 128 1664525 22695477 2147483647 2147483648 4294967291"
prog() {
  local i=0 k ruf=""
  for k in $KONST; do
    if [ "$2" = links ]; then echo "fn f$i(x: int64): int64 { return $k * x; }"
    else echo "fn f$i(x: int64): int64 { return x * $k; }"; fi
    echo "fn n$i(x: int64): int64 { return (0 - $k) * x; }"
    ruf="$ruf  PrintInt(f$i(v)); PrintStrLn(\"\"c); PrintInt(n$i(v)); PrintStrLn(\"\"c);"$'\n'
    i=$((i+1))
  done
  printf 'fn main(): int64 {\n  var v: int64 := 3037000500;\n%s  return 0;\n}\n' "$ruf"
}
for s in links rechts; do
  { echo "import std.io;"; prog x $s; } > $s.lyx
  timeout 300 "$LYXC" $s.lyx --std-path="$ROOT" -o $s > $s.log 2>&1 || { nok "bau_$s" "$(grep -m3 error $s.log)"; continue; }
  timeout 30 ./$s > $s.out 2>&1
done
[ -s links.out ] && cmp -s links.out rechts.out && ok werte_gleich || nok werte "$(diff links.out rechts.out | head -5)"
for k in $KONST; do echo $((k * 3037000500)); echo $((-k * 3037000500)); done > soll   # Ueberlauf wickelt wie imul
cmp -s soll links.out && ok werte_soll || nok werte_soll "$(diff soll links.out | head -5)"

# Erzeugnis: nur eine Funktion, nur die passende Konstante.
zaehl() {   # zaehl AUSDRUCK BYTEMUSTER
  printf 'fn f(x: int64): int64 { return %s; }\nfn main(): int64 { return f(1) & 1; }\n' "$1" > e.lyx
  timeout 300 "$LYXC" e.lyx --std-path="$ROOT" -o e > e.log 2>&1 || { echo bau; return; }
  od -An -v -tx1 e | tr -d ' \n' | grep -o "$2" | wc -l
}
# imul rax,rax,imm32 = 48 69 C0; imul rax,rax,imm8 = 48 6B C0
g="$(zaehl 'x + 0' 4869c00d661900)"
n="$(zaehl '1664525 * x' 4869c00d661900)"
[ "$n" -gt "$g" ] && ok imm32 || nok imm32 "$g -> $n"
g="$(zaehl 'x + 0' 486bc07f)"
n="$(zaehl '127 * x' 486bc07f)"
[ "$n" -gt "$g" ] && ok imm8 || nok imm8 "$g -> $n"
# ausserhalb von imm32 darf die Konstante nicht als (abgeschnittenes) Immediate erscheinen
n="$(zaehl '2147483648 * x' 4869c000000080)"
[ "$n" = 0 ] && ok kein_imm64 || nok kein_imm64 "$n"
# @overflow_check: die Immediate-Form setzt OF wie `imul rax, rbx`
printf '@overflow_check(true);\nfn f(x: int64): int64 { return 1664525 * x; }\nfn main(): int64 { return f(9000000000000000) & 1; }\n' > ov.lyx
timeout 300 "$LYXC" ov.lyx --std-path="$ROOT" -o ov > ov.log 2>&1 || nok bau_ov "$(grep -m3 error ov.log)"
timeout 30 ./ov 2>&1 | grep -q 'integer overflow' && ok ueberlauf || nok ueberlauf "keine Meldung"
[ $FAIL = 0 ] && echo "ALL PASS"
exit $FAIL
