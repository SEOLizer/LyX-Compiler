#!/usr/bin/env bash
# tests/mlkem_compress_konstzeit_3829_test.sh — #3829: mlkem_compress ohne
# Division durch q.
# `/ 3329` ist bei -O2 ein Magic-Multiply (Compiler), bei -O0 aber ein echtes
# `idiv` -- dessen Laufzeit haengt am Operanden (KyberSlash). Darum steht die
# Rechnung im Quelltext als Multiply-Shift, unabhaengig vom Optimierer.
# Gemessen am ERZEUGNIS (Disassemblat von mlkem_compress/mlkem_decompress
# bei -O0), mit Positivprobe: die Referenzfunktion mit Laufzeit-Divisor muss
# idiv enthalten, sonst waere die Suche blind. Die WERTE sichert die KAT
# (pqc_kat_test.sh) -- hier zusaetzlich ein Rundlauf Kapselung/Entkapselung.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
P=0; F=0
ok()  { echo "PASS $1"; P=$((P+1)); }
bad() { echo "FAIL $1${2:+ -- $2}"; F=$((F+1)); }

cat > "$TMP/k.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.alloc;
import std.crypto.pqc.mlkem;

// Positivprobe: Divisor erst zur Laufzeit bekannt -> echtes idiv.
fn referenz(x: int64, d: int64, q: int64): int64 {
  return (((1 << d) * x + 1664) / q) & ((1 << d) - 1);
}

fn main(): int64 {
  var seed: int64 := alloc(64);
  var i: int64 := 0;
  while (i < 64) { poke8(seed + i, i * 7 + 1); i += 1; }
  var pk: int64 := alloc(1184); var dk: int64 := alloc(2400);
  var ct: int64 := alloc(1088); var s1: int64 := alloc(32); var s2: int64 := alloc(32);
  var m: int64 := alloc(32);
  i := 0;
  while (i < 32) { poke8(m + i, i + 3); i += 1; }
  MLKEMKeyGen(seed, 3, pk, dk);
  MLKEMEncapsulate(pk, 3, m, ct, s1);
  MLKEMDecapsulate(dk, 3, ct, s2);
  var gleich: int64 := 1;
  i := 0;
  while (i < 32) { if (peek8(s1 + i) != peek8(s2 + i)) { gleich := 0; } i += 1; }
  Print("rundlauf "); PrintInt(gleich); PrintLn("");
  Print("ref "); PrintInt(referenz(peek8(m) + 1000, 10, 3329 + (peek8(ct) & 0))); PrintLn("");
  return 0;
}
LYXEOF
if ! ( cd "$ROOT" && timeout 600 "$LYXC" --std-path="$ROOT" -O0 --emit-asm "$TMP/k.lyx" -o "$TMP/k" ) >"$TMP/log" 2>&1; then
  echo "FAIL uebersetzt nicht:"; grep -m5 -iE 'error|parse' "$TMP/log"; exit 1
fi
( ulimit -v 4000000 -c 0; timeout 120 "$TMP/k" ) > "$TMP/aus.txt" 2>&1
grep -qx "rundlauf 1" "$TMP/aus.txt" && ok "Kapselung/Entkapselung: gleiches Geheimnis" || bad "Rundlauf" "$(cat "$TMP/aus.txt")"

rumpf() { awk -v f="$1:" '$0==f{g=1;next} g&&/^[A-Za-z_][A-Za-z_0-9.]*:$/{exit} g' "$TMP/k.asm"; }
for fn in main std.crypto.pqc.mlkem_mlkem_compress std.crypto.pqc.mlkem_mlkem_decompress; do
  n="$(rumpf "$fn" | grep -cE '\b(idiv|div)\b')"; z="$(rumpf "$fn" | wc -l)"
  if [ "$z" -lt 5 ]; then bad "$fn: Rumpf im Disassemblat" "nur $z Zeilen (Label fehlt?)"; continue; fi
  if [ "$fn" = main ]; then
    [ "$n" -ge 1 ] && ok "Positivprobe: main (mit eingesetzter referenz) enthaelt idiv ($n)" || bad "Positivprobe" "kein idiv in main -- Suche waere blind"
  else
    [ "$n" = 0 ] && ok "$fn: kein idiv/div bei -O0" || bad "$fn" "$n Divisionsbefehle"
  fi
done
echo; echo "Ergebnis: $P PASS, $F FAIL"
[ "$F" = 0 ] || exit 1
