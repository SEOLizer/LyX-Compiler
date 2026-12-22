#!/usr/bin/env bash
# tests/stack_limit_3820_test.sh -- #3820: @stack_limit zaehlt je Aufruf auch die
# Ruecksprungadresse und das gesicherte rbp (16 Byte). Die Erwartung kommt aus dem
# ERZEUGNIS (`sub rsp, N` im Disassemblat), nicht aus der Meldung: Schranke N+16 geht,
# N+15 nicht -- an der Grenze, beide Seiten. Dazu: Meldung zu Arrays stimmt,
# --static-analysis nennt den uebersetzten Rahmen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
# Rahmen von f und g aus dem Erzeugnis
printf 'fn g(x: int64): int64 { var a: int64[32]; a[x] := 1; return a[x]; }\nfn main(): int64 { return g(1) * 0; }\n' > "$TMP/p.lyx"
"$LYXC" "$TMP/p.lyx" --emit-asm -o "$TMP/p" >/dev/null 2>&1
G=$(grep -B1 -A3 "push rbp" "$TMP/p.asm" | grep -E "sub rsp, [0-9]{3,}" | head -1 | sed 's/.*sub rsp, //')
[ -n "$G" ] || { echo "FAIL kein Rahmen von g im Erzeugnis gefunden"; exit 1; }
echo "g: sub rsp, $G"
# Einzelrahmen: @stack_limit an g selbst
printf '@stack_limit(%s)\nfn g(x: int64): int64 { var a: int64[32]; a[x] := 1; return a[x]; }\nfn main(): int64 { return g(1) * 0; }\n' "$((G + 16))" > "$TMP/e1.lyx"
printf '@stack_limit(%s)\nfn g(x: int64): int64 { var a: int64[32]; a[x] := 1; return a[x]; }\nfn main(): int64 { return g(1) * 0; }\n' "$((G + 15))" > "$TMP/e2.lyx"
"$LYXC" "$TMP/e1.lyx" -o "$TMP/e1" >/dev/null 2>&1 && echo "PASS Rahmen+16 nimmt an" || { echo "FAIL Rahmen+16 abgewiesen"; FAIL=1; }
"$LYXC" "$TMP/e2.lyx" -o "$TMP/e2" >/dev/null 2>"$TMP/e2.err"; rc=$?
if [ $rc -ne 0 ] && grep -q "der Rahmen belegt $((G + 16)) Byte" "$TMP/e2.err"; then echo "PASS Rahmen+15 abgewiesen, Meldung nennt $((G + 16))"; else echo "FAIL Rahmen+15: rc=$rc $(grep -m1 error "$TMP/e2.err")"; FAIL=1; fi
# Kette: f ruft g; Summe = Rahmen f + Rahmen g + 2 * 16
printf 'fn g(x: int64): int64 { var a: int64[32]; a[x] := 1; return a[x]; }\n@stack_limit(100000)\nfn f(x: int64): int64 { return g(x) + 1; }\nfn main(): int64 { return f(1) * 0; }\n' > "$TMP/k.lyx"
# Summe = Rahmen f + Rahmen g (beide aus --static-analysis; g zusaetzlich oben gegen das Erzeugnis geprueft)
"$LYXC" "$TMP/k.lyx" --static-analysis -o "$TMP/k" >"$TMP/sa.out" 2>&1
fb=$(grep -E "^  f: [0-9]+ Byte" "$TMP/sa.out" | sed 's/^  f: \([0-9]*\) Byte.*/\1/'); gb=$(grep -E "^  g: [0-9]+ Byte" "$TMP/sa.out" | sed 's/^  g: \([0-9]*\) Byte.*/\1/')
if [ -n "$fb" ] && [ "$gb" = "$((G + 16))" ]; then echo "PASS --static-analysis nennt uebersetzte Rahmen (f=$fb, g=$gb)"; else echo "FAIL --static-analysis: f='$fb' g='$gb' (erwartet g=$((G + 16)))"; FAIL=1; fi
S=$((fb + gb))
sed -i "s/@stack_limit(100000)/@stack_limit($((S - 1)))/" "$TMP/k.lyx"
"$LYXC" "$TMP/k.lyx" -o "$TMP/k2" >/dev/null 2>"$TMP/k.err"; rc=$?
if [ $rc -ne 0 ] && grep -q "Aufrufkette belegt $S Byte" "$TMP/k.err"; then echo "PASS Kette: Summe $S, Schranke $((S - 1)) abgewiesen"; else echo "FAIL Kette: rc=$rc $(grep -m1 error "$TMP/k.err")"; FAIL=1; fi
if grep -q "Arrays liegen NICHT im Rahmen" "$TMP/k.err"; then echo "FAIL falsche Array-Aussage steht noch in der Meldung"; FAIL=1; else echo "PASS Meldung behauptet nicht mehr, Arrays lagen nicht im Rahmen"; fi
sed -i "s/@stack_limit($((S - 1)))/@stack_limit($S)/" "$TMP/k.lyx"
"$LYXC" "$TMP/k.lyx" -o "$TMP/k3" >/dev/null 2>&1 && echo "PASS Kette: Schranke = Summe nimmt an" || { echo "FAIL Kette: Schranke = Summe abgewiesen"; FAIL=1; }
exit $FAIL
