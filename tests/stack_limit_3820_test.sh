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
# #3893: `a[x] := 1` legt den Wert einmal auf den Stapel -- eine push-Stufe.
P=8
# Einzelrahmen: @stack_limit an g selbst
printf '@stack_limit(%s)\nfn g(x: int64): int64 { var a: int64[32]; a[x] := 1; return a[x]; }\nfn main(): int64 { return g(1) * 0; }\n' "$((G + 16 + P))" > "$TMP/e1.lyx"
printf '@stack_limit(%s)\nfn g(x: int64): int64 { var a: int64[32]; a[x] := 1; return a[x]; }\nfn main(): int64 { return g(1) * 0; }\n' "$((G + 15 + P))" > "$TMP/e2.lyx"
"$LYXC" "$TMP/e1.lyx" -o "$TMP/e1" >/dev/null 2>&1 && echo "PASS Rahmen+16 nimmt an" || { echo "FAIL Rahmen+16 abgewiesen"; FAIL=1; }
"$LYXC" "$TMP/e2.lyx" -o "$TMP/e2" >/dev/null 2>"$TMP/e2.err"; rc=$?
if [ $rc -ne 0 ] && grep -q "der Rahmen belegt $((G + 16 + P)) Byte" "$TMP/e2.err"; then echo "PASS Rahmen+15 abgewiesen, Meldung nennt $((G + 16 + P))"; else echo "FAIL Rahmen+15: rc=$rc $(grep -m1 error "$TMP/e2.err")"; FAIL=1; fi
# Kette: f ruft g; Summe = Rahmen f + Rahmen g + 2 * 16
printf 'fn g(x: int64): int64 { var a: int64[32]; a[x] := 1; return a[x]; }\n@stack_limit(100000)\nfn f(x: int64): int64 { return g(x) + 1; }\nfn main(): int64 { return f(1) * 0; }\n' > "$TMP/k.lyx"
# Summe = Rahmen f + Rahmen g (beide aus --static-analysis; g zusaetzlich oben gegen das Erzeugnis geprueft)
"$LYXC" "$TMP/k.lyx" --static-analysis -o "$TMP/k" >"$TMP/sa.out" 2>&1
fb=$(grep -E "^  f: [0-9]+ Byte" "$TMP/sa.out" | sed 's/^  f: \([0-9]*\) Byte.*/\1/'); gb=$(grep -E "^  g: [0-9]+ Byte" "$TMP/sa.out" | sed 's/^  g: \([0-9]*\) Byte.*/\1/')
if [ -n "$fb" ] && [ "$gb" = "$((G + 16 + P))" ]; then echo "PASS --static-analysis nennt uebersetzte Rahmen (f=$fb, g=$gb)"; else echo "FAIL --static-analysis: f='$fb' g='$gb' (erwartet g=$((G + 16 + P)))"; FAIL=1; fi
S=$((fb + gb))
sed -i "s/@stack_limit(100000)/@stack_limit($((S - 1)))/" "$TMP/k.lyx"
"$LYXC" "$TMP/k.lyx" -o "$TMP/k2" >/dev/null 2>"$TMP/k.err"; rc=$?
if [ $rc -ne 0 ] && grep -q "Aufrufkette belegt $S Byte" "$TMP/k.err"; then echo "PASS Kette: Summe $S, Schranke $((S - 1)) abgewiesen"; else echo "FAIL Kette: rc=$rc $(grep -m1 error "$TMP/k.err")"; FAIL=1; fi
if grep -q "Arrays liegen NICHT im Rahmen" "$TMP/k.err"; then echo "FAIL falsche Array-Aussage steht noch in der Meldung"; FAIL=1; else echo "PASS Meldung behauptet nicht mehr, Arrays lagen nicht im Rahmen"; fi
sed -i "s/@stack_limit($((S - 1)))/@stack_limit($S)/" "$TMP/k.lyx"
"$LYXC" "$TMP/k.lyx" -o "$TMP/k3" >/dev/null 2>&1 && echo "PASS Kette: Schranke = Summe nimmt an" || { echo "FAIL Kette: Schranke = Summe abgewiesen"; FAIL=1; }
# #3893: push-Tiefe (Argumente ab dem siebten). Erwartung aus dem ERZEUGNIS: die
# geradlinige Funktion f, laufende Summe push/pop/add rsp.
cat > "$TMP/q.lyx" <<'LYX'
fn h(a: int64, b: int64, c: int64, d: int64, e: int64, f: int64, g: int64, i: int64): int64 { var s: int64 := 0; for k := 0 to 3 do { s := s + a+b+c+d+e+f+g+i; } return s; }
fn f(x: int64): int64 { return x + (h(1,2,3,4,5,6,7,x) + 1); }
fn main(): int64 { PrintInt(f(1)); return 0; }
LYX
"$LYXC" "$TMP/q.lyx" --emit-asm --static-analysis -o "$TMP/q" >"$TMP/q.out" 2>&1
E=$(awk '/^f:/{p=1;next} /^main:/{p=0} p' "$TMP/q.asm" | awk '
  / sub rsp, / && !S { S=$NF; next }
  / push rbp$/ { next }
  / push / { d+=8; if (d>m) m=d; next }
  / pop / { d-=8; next }
  / add rsp, / { d-=$NF; next }
  END { print S + 16 + m }')
ist=$(grep -E "^  f: [0-9]+ Byte" "$TMP/q.out" | sed 's/^  f: \([0-9]*\) Byte.*/\1/')
if [ "$ist" = "$E" ] && [ "$E" -gt 100 ]; then echo "PASS push-Tiefe mitgezaehlt ($ist Byte)"; else echo "FAIL push-Tiefe: gemeldet '$ist', Erzeugnis $E"; FAIL=1; fi
for l in "$E 0" "$((E - 1)) 1"; do
  set -- $l
  sed "s/^fn f(x/@stack_limit($1) fn f(x/" "$TMP/q.lyx" > "$TMP/q2.lyx"
  "$LYXC" "$TMP/q2.lyx" -o "$TMP/q2" >"$TMP/q2.err" 2>&1
  if grep -q "der Rahmen belegt" "$TMP/q2.err"; then g=1; else g=0; fi
  [ $g = $2 ] && echo "PASS Rahmenpruefung Schranke $1" || { echo "FAIL Rahmenpruefung Schranke $1: $(grep -m1 error "$TMP/q2.err")"; FAIL=1; }
done
exit $FAIL
