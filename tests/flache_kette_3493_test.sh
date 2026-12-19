#!/usr/bin/env bash
# tests/flache_kette_3493_test.sh -- #3493: Uebersetzungszeit eines flachen
# Ausdrucks wuchs quadratisch (sema, Codegen, ir_lower, Linter), bei Variablen
# kubisch; die IR-Ziele brachen ab 4096 Gliedern ab, x86-64 nicht.
# Gemessen wird das VERHAELTNIS ueber vier Verdopplungen (linear: 16,
# quadratisch: 256), nicht eine absolute Frist.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"; LYXC=$(realpath "$LYXC")
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
cd "$T" || exit 1
kette() {  # $1 = Glieder
    python3 -c "print('unit main;\nfn main(): int64 { var v: int64 := 1; var x: int64 := '+'+'.join(['v']*$1)+'; return x & 1; }')" > "k$1.lyx"
}
kette 2000; kette 32000
# Vorzeichenkette: dieselbe Messung, die Merker muessen auch NK_UNOP decken.
for n in 2000 32000; do
    python3 -c "print('unit main;\nfn main(): int64 { var v: int64 := 1; var x: int64 := '+'- '*$n+'v; return x & 1; }')" > "u$n.lyx"
done
# ms; 1 bei Fehlschlag oder Zeitueberschreitung (rc)
ms() { local a=$(date +%s%N); timeout 120 "$LYXC" "$@" >/dev/null 2>&1 || return 1; echo $(( ($(date +%s%N) - a) / 1000000 )); }
for art in "--target=x86_64" "--target=arm64" "--target=riscv" "--lint-only"; do
    k=$(ms k2000.lyx $art -o k.bin) || { nok "$art klein" "uebersetzt nicht"; continue; }
    g=$(ms k32000.lyx $art -o k.bin) || { nok "$art gross" "uebersetzt nicht"; continue; }
    [ "$k" -lt 100 ] && k=100
    if [ "$g" -le $(( k * 48 )) ]; then ok "$art ${k}ms -> ${g}ms"; else nok "$art" "${k}ms -> ${g}ms"; fi
    k=$(ms u2000.lyx $art -o k.bin) || { nok "unaer $art klein" "uebersetzt nicht"; continue; }
    g=$(ms u32000.lyx $art -o k.bin) || { nok "unaer $art gross" "uebersetzt nicht"; continue; }
    [ "$k" -lt 100 ] && k=100
    if [ "$g" -le $(( k * 48 )) ]; then ok "unaer $art ${k}ms -> ${g}ms"; else nok "unaer $art" "${k}ms -> ${g}ms"; fi
done
# Summe aus 4097 VARIABLEN: alle Ziele nehmen sie an und rechnen richtig.
python3 -c "
n=4097
print('unit main;\nfn main(): int64 {')
for i in range(n): print('var v%d: int64 := 1;'%i)
print('var x: int64 := '+'+'.join('v%d'%i for i in range(n))+'; PrintInt(x); return 0; }')" > v.lyx
pruefe() {  # $1 = Ziel, $2 = Laeufer
    if ! timeout 120 "$LYXC" v.lyx --target=$1 -o v.bin >/dev/null 2>&1; then nok "variablen $1" "uebersetzt nicht"
    elif [ -n "$2" ] && ! command -v "$2" >/dev/null; then ok "variablen $1 (nur uebersetzt)"
    elif [ "$($2 ./v.bin)" = 4097 ]; then ok "variablen $1"
    else nok "variablen $1" "falsche Summe"; fi
}
pruefe x86_64 ""
pruefe arm64 "${QEMU_ARM64:-fehlt}"
pruefe riscv "${QEMU_RISCV64:-fehlt}"
# Die Schranke der Ausdruckstiefe gilt auf allen Zielen gleich (in Bloecken).
for n in 60000 60001; do
    python3 -c "print('unit main;\nfn main(): int64 { var v: int64 := 1; { { { var x: int64 := '+'+'.join(['v']*($n+1))+'; } } } return 0; }')" > "s$n.lyx"
done
for z in x86_64 arm64 riscv; do
    if timeout 120 "$LYXC" s60000.lyx --target=$z -o s.bin >/dev/null 2>&1; then ok "schranke $z nimmt 60000"; else nok "schranke $z nimmt 60000"; fi
    out=$(timeout 120 "$LYXC" s60001.lyx --target=$z -o s.bin 2>&1); rc=$?
    if [ $rc = 1 ] && echo "$out" | grep -q "60000 Rechenoperatoren"; then ok "schranke $z weist 60001 ab"; else nok "schranke $z weist 60001 ab" "rc=$rc"; fi
done
echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
