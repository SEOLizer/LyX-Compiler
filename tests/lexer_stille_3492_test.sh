#!/usr/bin/env bash
# tests/lexer_stille_3492_test.sh -- #3492: Nullbyte, offener Blockkommentar,
# offene Zeichenkette / offenes Zeichenliteral wurden mit rc 0 angenommen und
# der Rest der Datei nicht gelesen. Gegenseite: geschlossene Faelle uebersetzen.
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
# $1 = Name, $2 = erwartete Meldung; die Quelle liegt in $1.lyx
abweisen() {
    out=$("$LYXC" "$1.lyx" -o "$1.bin" 2>&1); rc=$?
    if [ $rc -ne 0 ] && echo "$out" | grep -qF "$2"; then ok "$1"; else nok "$1" "rc=$rc"; fi
}
printf 'unit main;\nfn main(): int64 { return 3; }\n\0fn kaputt( {{{\n' > nul.lyx
abweisen nul "line 3: Nullbyte"
printf 'unit main;\nfn main(): int64 { return 0; }\n/* offen\nfn x( {{{\n' > kommentar.lyx
abweisen kommentar "line 3: Blockkommentar"
printf 'unit main;\nfn main(): int64 { var s: pchar := "ab;\n PrintStr(s); return 0; }\n' > kette.lyx
abweisen kette "line 2: Zeichenkette"
printf "unit main;\nfn main(): int64 { var c: int64 := 'a; return c; }\n" > zeichen.lyx
abweisen zeichen "line 2: Zeichenliteral"
mkdir imp
printf 'unit imp.u;\npub fn f(): int64 { return 1; }\n\0x\n' > imp/u.lyx
printf 'unit main;\nimport imp.u;\nfn main(): int64 { return f(); }\n' > importiert.lyx
abweisen importiert "Nullbyte im Quelltext der Unit"
printf "unit main;\nfn main(): int64 { var c: int64 := 'a'; var s: pchar := \"\\\\\"\"; return c - 97; }\n/* zu */" > gut.lyx
if "$LYXC" gut.lyx -o gut.bin >/dev/null 2>&1 && ./gut.bin; then ok gut; else nok gut; fi
echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
