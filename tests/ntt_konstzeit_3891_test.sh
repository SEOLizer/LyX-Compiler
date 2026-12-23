#!/usr/bin/env bash
# tests/ntt_konstzeit_3891_test.sh -- #3891: CtDivKonst/kmod in std/crypto/ntt.lyx
# ohne div/idiv. WERT: gegen `/` mit Laufzeit-Divisor (echtes idiv) fuer
# alle vier Divisoren, Grenzen k*d-1, k*d, k*d+1 bis 2^46 und beide Vorzeichen;
# Kyber zusaetzlich lueckenlos 0..q^2. ERZEUGNIS: Disassemblat bei -O0 ohne
# div in CtDivKonst/kmod, mit Positivprobe (main mit Referenz hat idiv).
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
import std.crypto.ntt;

fn referenz(x: int64, d: int64): int64 { return x / d; }

fn pruef(x: int64, d: int64): int64 {
  var f: int64 := 0;
  if (CtDivKonst(x, d) != referenz(x, d)) { f += 1; }
  if (CtDivKonst(0 - x, d) != referenz(0 - x, d)) { f += 1; }
  return f;
}

fn grenzen(d: int64): int64 {
  var f: int64 := 0;
  var max: int64 := (1 << 46) - 1;
  var k: int64 := 1;
  var n: int64 := 0;
  // k laeuft dicht am Anfang, danach in krummen Schritten bis max/d
  while (k * d + 1 <= max) {
    f += pruef(k * d - 1, d) + pruef(k * d, d) + pruef(k * d + 1, d);
    n += 1;
    if (n < 5000) { k += 1; } else { k += (max / d) / 200000 + 1; }
  }
  f += pruef(0, d) + pruef(1, d) + pruef(max, d);
  var x: int64 := 12345;
  var i: int64 := 0;
  while (i < 2000000) {
    x := (x * 1103515245 + 12345) & max;
    f += pruef(x, d);
    i += 1;
  }
  return f;
}

fn main(): int64 {
  var f: int64 := grenzen(3329) + grenzen(8380417) + grenzen(190464) + grenzen(523776);
  var x: int64 := 0;
  while (x < 3329 * 3329) {
    if (CtDivKonst(x, 3329) != referenz(x, 3329)) { f += 1; }
    x += 1;
  }
  Print("fehler "); PrintInt(f); PrintLn("");
  return 0;
}
LYXEOF
if ! ( cd "$ROOT" && timeout 600 "$LYXC" --std-path="$ROOT" "$TMP/k.lyx" -o "$TMP/k" ) >"$TMP/log" 2>&1 \
 || ! ( cd "$ROOT" && timeout 600 "$LYXC" --std-path="$ROOT" -O0 --emit-asm "$TMP/k.lyx" -o "$TMP/k0" ) >>"$TMP/log" 2>&1; then
  echo "FAIL uebersetzt nicht:"; grep -m5 -iE 'error|parse' "$TMP/log"; exit 1
fi
( ulimit -v 4000000 -c 0; timeout 300 "$TMP/k" ) > "$TMP/aus.txt" 2>&1
grep -qx "fehler 0" "$TMP/aus.txt" && ok "CtDivKonst gleich '/' (Grenzen, Zufall, Kyber lueckenlos)" || bad "Werte" "$(head -3 "$TMP/aus.txt")"

rumpf() { awk -v f="$1:" '$0==f{g=1;next} g&&/^[A-Za-z_][A-Za-z_0-9.]*:$/{exit} g' "$TMP/k0.asm"; }
for fn in CtDivKonst std.crypto.ntt_kmod; do
  z="$(rumpf "$fn" | wc -l)"; n="$(rumpf "$fn" | grep -cE '\b(idiv|div)\b')"
  if [ "$z" -lt 5 ]; then bad "$fn: Rumpf im Disassemblat" "nur $z Zeilen"; continue; fi
  [ "$n" = 0 ] && ok "$fn: kein idiv/div bei -O0" || bad "$fn" "$n Divisionsbefehle"
done
grep -qE '\bidiv\b' "$TMP/k0.asm" && ok "Positivprobe: Referenz erzeugt idiv" || bad "Positivprobe" "kein idiv -- Suche blind"
echo; echo "Ergebnis: $P PASS, $F FAIL"
[ "$F" = 0 ] || exit 1
