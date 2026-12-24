#!/usr/bin/env bash
# tests/mldsa_konstzeit_4024_test.sh -- #4024: die Koeffizientenhelfer in
# std/crypto/pqc/mldsa.lyx verzweigen nicht mehr auf Geheimnisse.
# WERT: die aus der Unit geschnittenen Funktionen gegen die verzweigende
# Fassung nach FIPS 204, lueckenlos ueber r in [0,q) fuer beide alpha.
# ERZEUGNIS: Disassemblat bei -O0 ohne bedingten Sprung, mit Positivprobe.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
P=0; F=0
ok()  { echo "PASS $1"; P=$((P+1)); }
bad() { echo "FAIL $1${2:+ -- $2}"; F=$((F+1)); }
FNS="highbits lowbits make_hint_coeff pack_eta unpack_eta pack_z_coeff unpack_z_coeff"

{
  printf 'unit main;\nimport std.io;\nimport std.crypto.ntt;\n\n'
  echo 'fn vorweg(): int64 { return 0; }   // der erste Rumpf bekommt in --emit-asm kein Label'
  for f in $FNS; do awk -v p="fn $f(" 'index($0,p)==1{g=1} g{print} g&&/^}/{exit}' "$ROOT/std/crypto/pqc/mldsa.lyx"; done
  cat <<'LYXEOF'
fn zentriert(r: int64, a: int64): int64 {
  var r0: int64 := r % a;
  if (r0 > a / 2) { r0 := r0 - a; }
  return r0;
}
fn refHigh(r: int64, a: int64): int64 {
  var r0: int64 := zentriert(r, a);
  if (r - r0 == 8380416) { return 0; }
  return (r - r0) / a;
}
fn refLow(r: int64, a: int64): int64 {
  var r0: int64 := zentriert(r, a);
  if (r - r0 == 8380416) { return r0 - 1; }
  return r0;
}
fn refPack(c: int64, g: int64): int64 { if (c <= g) { return g - c; } return g + 8380417 - c; }
fn refUnpack(e: int64, g: int64): int64 { var c: int64 := g - e; if (c < 0) { return c + 8380417; } return c; }

fn lauf(a: int64): int64 {
  var f: int64 := 0;
  var r: int64 := 0;
  while (r < 8380417) {
    if (highbits(r, a) != refHigh(r, a)) { f += 1; }
    if (lowbits(r, a) != refLow(r, a)) { f += 1; }
    var z: int64 := (r * 48271 + 17) % 8380417;
    var h: int64 := 0;
    if (refHigh(r, a) != refHigh((r + z) % 8380417, a)) { h := 1; }
    if (make_hint_coeff(z, r, a) != h) { f += 1; }
    r += 1;
  }
  return f;
}

fn main(): int64 {
  var f: int64 := lauf(190464) + lauf(523776);
  var c: int64 := 0;
  while (c < 8380417) {
    if (pack_eta(c, 2) != refPack(c, 2) || pack_eta(c, 4) != refPack(c, 4)) { f += 1; }
    if (pack_z_coeff(c, 131072) != refPack(c, 131072) || pack_z_coeff(c, 524288) != refPack(c, 524288)) { f += 1; }
    c += 1;
  }
  c := 0;
  while (c < 1048576) {
    if (unpack_eta(c, 4) != refUnpack(c, 4) || unpack_z_coeff(c, 131072) != refUnpack(c, 131072)) { f += 1; }
    c += 1;
  }
  Print("fehler "); PrintInt(f); PrintLn("");
  return 0;
}
LYXEOF
} > "$TMP/k.lyx"
if ! ( cd "$ROOT" && timeout 600 "$LYXC" --std-path="$ROOT" "$TMP/k.lyx" -o "$TMP/k" ) >"$TMP/log" 2>&1 \
 || ! ( cd "$ROOT" && timeout 600 "$LYXC" --std-path="$ROOT" -O0 --emit-asm "$TMP/k.lyx" -o "$TMP/k0" ) >>"$TMP/log" 2>&1; then
  echo "FAIL uebersetzt nicht:"; grep -m5 -iE 'error|parse' "$TMP/log"; exit 1
fi
( ulimit -v 4000000 -c 0; timeout 300 "$TMP/k" ) > "$TMP/aus.txt" 2>&1
grep -qx "fehler 0" "$TMP/aus.txt" && ok "Werte gleich der verzweigenden Fassung" || bad "Werte" "$(head -3 "$TMP/aus.txt")"

rumpf() { awk -v f="$1:" '$0==f{g=1;next} g&&/^[A-Za-z_][A-Za-z_0-9.]*:$/{exit} g' "$TMP/k0.asm"; }
spruenge() { rumpf "$1" | grep -cP '\sj(?!mp)[a-z]+\s+0x'; }
for fn in $FNS; do
  z="$(rumpf "$fn" | wc -l)"; n="$(spruenge "$fn")"
  if [ "$z" -lt 5 ]; then bad "$fn: Rumpf im Disassemblat" "nur $z Zeilen"; continue; fi
  [ "$n" = 0 ] && ok "$fn: kein bedingter Sprung bei -O0" || bad "$fn" "$n bedingte Spruenge"
done
[ "$(spruenge zentriert)" -gt 0 ] && ok "Positivprobe: Referenz springt" || bad "Positivprobe" "kein Sprung -- Suche blind"
echo; echo "Ergebnis: $P PASS, $F FAIL"
[ "$F" = 0 ] || exit 1
