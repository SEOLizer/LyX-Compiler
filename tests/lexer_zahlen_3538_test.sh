#!/usr/bin/env bash
# tests/lexer_zahlen_3538_test.sh -- #3538: ein Ganzzahlliteral ueber 2^64-1
# lief still ueber (18446744073709551623 wurde 7, rc 0). #3571: die Praefixe
# %11 (binaer) und &10 (oktal) aus docs/ebnf.md waren ein Parse error.
# Wirkung gemessen: Programmausgabe und Abweisung mit Meldung, nicht das
# Vorhandensein eines Textes. Gegenseite: 2^64-1 bleibt gueltig, und % und &
# nach einem Operanden bleiben Rest und UND.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"; LYXC=$(realpath "$LYXC")
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null
cd "$T" || exit 1

# #3538: abweisen mit Meldung, rc != 0, kein Erzeugnis
abweisen() {
    out=$("$LYXC" "$1.lyx" -o "$1.bin" 2>&1); rc=$?
    if [ $rc -ne 0 ] && echo "$out" | grep -qF "$2" && [ ! -e "$1.bin" ]; then ok "$1"; else nok "$1" "rc=$rc"; fi
}
# $1 = Name, $2 = erwartete Ausgabe des Programms
laufen() {
    if "$LYXC" "$1.lyx" -o "$1.bin" >/dev/null 2>&1 && [ "$(./$1.bin)" = "$2" ]; then ok "$1"
    else nok "$1" "Ausgabe ungleich '$2'"; fi
}
printf 'fn main(): int64 { var x: int64 := 18446744073709551623; return x; }\n' > ueber.lyx
abweisen ueber "ueber 64 Bit"
printf 'fn main(): int64 { var x: int64 := 0x10000000000000000; return 0; }\n' > ueberhex.lyx
abweisen ueberhex "ueber 64 Bit"
{ printf 'fn main(): int64 { var x: int64 := '; head -c 1000000 /dev/zero | tr '\0' '9'; printf '; return x; }\n'; } > lang.lyx
abweisen lang "ueber 64 Bit"
printf 'fn main(): int64 { var x: int64 := $10000000000000000; return 0; }\n' > dollarueber.lyx
abweisen dollarueber "ueber 64 Bit"
printf 'fn main(): int64 { PrintLn(18446744073709551615); PrintLn(0xFFFFFFFFFFFFFFFF); PrintLn($FFFFFFFFFFFFFFFF); return 0; }\n' > grenze.lyx
# 2^64-1 als Bitmuster: PrintLn druckt es vorzeichenbehaftet als -1
laufen grenze "$(printf '%s\n%s\n%s' -1 -1 -1)"
# #3571: Praefixe nach Operator/Klammer/return; nach Operand bleibt es Rest/UND
printf 'fn main(): int64 { PrintLn(%%11); PrintLn(&10); return 0; }\n' > praefix.lyx
laufen praefix "$(printf '3\n8')"
printf 'fn f(): int64 { return %%101; }\nfn main(): int64 { var a: int64 := 7; PrintLn(a %%3); PrintLn(13 &6); PrintLn(f()); return 0; }\n' > rest.lyx
laufen rest "$(printf '1\n4\n5')"
# Typwort vor dem Operator ist Operand-Ende: UND und Rest, kein Praefix
printf 'fn main(): int64 { var b: int64 := 7; PrintLn(b as int64 &6); PrintLn(7 as int64 %%10); return 0; }\n' > typwort.lyx
laufen typwort "$(printf '6\n7')"
echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
