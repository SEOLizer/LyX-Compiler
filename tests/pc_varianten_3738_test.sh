#!/usr/bin/env bash
# tests/pc_varianten_3738_test.sh -- #3738 (Teil): die @energy-Stufen sind die
# Varianten je Funktion (pc-spezifikation §4). Belegt: verschiedener Code,
# gleiche Ergebnisse ueber Restlaengen, gepruefte Summe bleibt auf jeder Stufe
# skalar, ohne --target-cpu keine Befehle ueber SSE2.
# Die ISA-Liste nennt nur uebliche Befehle; vollstaendig prueft erst qemu64.
# NICHT belegt: kein Zugriff hinter das Feld (Schutzseite), Regelprotokoll.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# summe(n) ueber die ersten n Elemente; Breite der int64-Vektorschleife ist 2
prog() { # stufe pruefung laengen
  printf '%s\n@energy(%s) fn summe(n: int64, erst: int64): int64 { var a: int64[64]; for i := 0 to 63 do { a[i] := i; } a[0] := erst; a[1] := 1; a[2] := 0 - 1; var s: int64 := 0; for i := 0 to n - 1 do { s := s + a[i]; } return s; }\n' "$2" "$1"
  printf 'fn main(): int64 {'; for n in $3; do printf ' PrintInt(summe(%s, %s)); PrintLn(""c);' "$n" "${4:-7}"; done; printf ' return 0; }\n'
}
baue() { "$LYXC" --std-path="$ROOT" p.lyx -o "$1" --emit-asm > log 2>&1; }
rumpf() { awk '/^summe:/{p=1;next} /^main:/{p=0} p' "$1.asm"; }

L="0 1 2 3 4 5 63 64"
for e in 1 3 5; do
  prog $e "" "$L" > p.lyx; baue e$e || no "Stufe $e" "$(grep -m2 error log)"
  ./e$e > e$e.out; rumpf e$e | sed -E 's/^ *[0-9a-f]+  ([0-9a-f]{2} )+ *//' | awk '{print $1}' > e$e.asm.txt   # nur Mnemonics
  rumpf e$e | grep -qE 'ymm|zmm|pmulld|pmulq|pcmpgtq|pcmpeqq|popcnt|pshufb' && no "ISA Stufe $e" "Befehl ueber SSE2" || ok
done
[ "$(wc -l < e1.out)" = 8 ] && ok || no Ausgabe "$(cat e1.out)"
cmp -s e1.out e3.out && cmp -s e1.out e5.out && ok || no "Differenz" "$(paste e1.out e3.out e5.out)"
cmp -s e1.asm.txt e5.asm.txt && no "zwei Varianten" "Stufe 1 und 5 erzeugen denselben Code" || ok

# gepruefte Summe [INT64_MAX, 1, -1]: jede Stufe bricht gleich ab, ohne Vektorbefehle
for e in 1 3 5; do
  prog $e "@overflow_check(true);" 3 9223372036854775807 > p.lyx; baue c$e || no "geprueft $e" "$(grep -m2 error log)"
  ./c$e > c.out 2>&1; rc=$?
  [ $rc = 1 ] && grep -q "integer overflow" c.out && ok || no "Ueberlauf Stufe $e" "rc=$rc $(cat c.out)"
  rumpf c$e | grep -q 'paddq' && no "geprueft vektorisiert $e" "paddq trotz @overflow_check" || ok
done
# Gegenprobe: ungeprueft ist die Summe vektorisiert (sonst sagt die Zeile oben nichts)
rumpf e5 | grep -q 'paddq' && ok || no "Gegenprobe" "Stufe 5 ohne Vektorbefehl"

# nie ein Befehl, den die Ziel-CPU nicht hat
if command -v qemu-x86_64 >/dev/null; then
  qemu-x86_64 -cpu qemu64 ./e5 > q.out 2>&1 && cmp -s q.out e1.out && ok || no "qemu64" "$(head -3 q.out)"
else echo "HINWEIS: qemu-x86_64 fehlt, CPU ohne AVX nicht gefahren"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
