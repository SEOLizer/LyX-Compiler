#!/usr/bin/env bash
# tests/mcdc_limit_3842_test.sh -- #3842: die vom Parser aus limit(N)/exhausted erzeugten `if`
# (Schrankenpruefung, exhausted-Zweig) sind keine Entscheidungen des Programms und zaehlen
# in MC/DC nicht. Vorher meldete eine begrenzte for-Schleife mit exhausted 3 statt 1 Entscheidung,
# und --mcdc-laufzeit gab dem Schrankenvergleich `__limK > N` die Entscheidungsnummer 0.
#
# Gemessen wird die WIRKUNG:
#   1. Struktur (--mcdc): Zahl der Entscheidungen, mit und ohne exhausted.
#   2. Laufzeit (x86-64, arm64/riscv64 unter qemu, wo vorhanden): das EINE echte `if` im Rumpf
#      traegt die Nummer 0; Auswertungen = Rumpfdurchlaeufe (4), wahr = 2. Mit dem Schrankenvergleich
#      als Nummer 0 waere "wahr" 0. Die .mcdc nennt keinen `__lim`-Vergleich.
#   3. Gegenseite: die Schranke wirkt weiter -- exhausted laeuft bei Ueberschreitung, ohne
#      exhausted bricht limit ab (Verhalten unveraendert).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > s1.lyx <<'LYX'
fn main(): int64 {
  var s: int64 := 0;
  for i in 0..3 limit(10) { s := s + i; } exhausted { s := 99; }
  return s;
}
LYX
cat > s2.lyx <<'LYX'
fn main(): int64 {
  var s: int64 := 0;
  for i in 0..3 limit(10) { s := s + i; }
  return s;
}
LYX
cat > s3.lyx <<'LYX'
fn main(): int64 {
  var s: int64 := 0;
  var k: int64 := 0;
  repeat { k := k + 1; } until (k > 2) limit(10) exhausted { s := 1; }
  return s;
}
LYX
cnt() { "$LYXC" --std-path="$ROOT" --mcdc "$1.lyx" -o "$1" 2>&1 | sed -n 's/.*Total decision points: \([0-9]*\).*/\1/p'; }
# for = 1 Entscheidung (1 Bedingung); repeat-until = 0 (kein eigener Knoten im Zaehler)
[ "$(cnt s1)" = 1 ] && ok "struktur-for-exhausted" || no "struktur-for-exhausted" "$(cnt s1)"
[ "$(cnt s2)" = 1 ] && ok "struktur-for-limit" || no "struktur-for-limit" "$(cnt s2)"
n3=$(cnt s3); [ "$n3" = 0 ] && ok "struktur-repeat-exhausted" || no "struktur-repeat-exhausted" "$n3"

cat > p.lyx <<'LYX'
fn main(): int64 {
  var s: int64 := 0;
  for i in 0..3 limit(10) {
    if (i > 1) { s := s + 1; }
  } exhausted { s := 99; }
  var j: int64 := 0;
  while (j < 3) limit(5) { j := j + 1; }
  return McdcAuswertungen(0) * 10 + McdcWahr(0) + s * 0;
}
LYX
# Schranke ueberschritten: exhausted laeuft (rc 5), ohne exhausted bricht limit ab (rc != 0)
cat > e.lyx <<'LYX'
fn main(): int64 {
  var s: int64 := 0;
  for i in 0..9 limit(3) { s := s + 1; } exhausted { s := s + 100; }
  return s - 100;
}
LYX
cat > f.lyx <<'LYX'
fn main(): int64 {
  var s: int64 := 0;
  for i in 0..9 limit(3) { s := s + 1; }
  return 0;
}
LYX

# #3895: `for k, v in m` erzeugt ein `if` (Platz belegt?) -- keine Entscheidung. Vorher zaehlte es
# mit: 2 Entscheidungen statt 1, und McdcAuswertungen(0) traf die Belegt-Pruefung.
cat > m.lyx <<'LYX'
fn main(): int64 {
  var m: Map<int64, int64> := {1: 2, 3: 4};
  var s: int64 := 0;
  for k, v in m { if (k > 1) { s := s + v; } }
  return McdcAuswertungen(0) * 10 + McdcWahr(0) + s * 0;
}
LYX
[ "$(cnt m)" = 1 ] && ok "struktur-for-map" || no "struktur-for-map" "$(cnt m)"

ZIELE="linux"
[ -n "$QEMU_ARM64" ] && ZIELE="$ZIELE arm64"
[ -n "$QEMU_RISCV64" ] && ZIELE="$ZIELE riscv64"
for t in $ZIELE; do
  Q=""; [ "$t" = arm64 ] && Q=$QEMU_ARM64; [ "$t" = riscv64 ] && Q=$QEMU_RISCV64
  if "$LYXC" --std-path="$ROOT" --target="$t" --mcdc-laufzeit p.lyx -o "p.$t" >"p.$t.log" 2>&1; then
    rm -f "p.$t.mcdc"; $Q "./p.$t" >/dev/null 2>&1; rc=$?
    [ "$rc" = 42 ] && ok "$t-nummer0-ist-das-echte-if (4 Auswertungen, 2 wahr)" || no "$t-nummer0" "rc=$rc, erwartet 42"
    if [ -s "p.$t.mcdc" ] && ! grep -aq '__lim' "p.$t.mcdc"; then ok "$t-mcdc-ohne-schrankenvergleich"; else no "$t-mcdc-ohne-schrankenvergleich" "$(strings "p.$t.mcdc" | head -3)"; fi
  else no "$t-bau" "$(grep -i error "p.$t.log" | head -1)"; fi
  if "$LYXC" --std-path="$ROOT" --target="$t" --mcdc-laufzeit m.lyx -o "m.$t" >"m.$t.log" 2>&1; then
    $Q "./m.$t" >/dev/null 2>&1; rc=$?
    [ "$rc" = 21 ] && ok "$t-for-map-nur-das-echte-if" || no "$t-for-map" "rc=$rc, erwartet 21"
  else no "$t-for-map-bau" "$(grep -i error "m.$t.log" | head -1)"; fi
  "$LYXC" --std-path="$ROOT" --target="$t" e.lyx -o "e.$t" >/dev/null 2>&1; $Q "./e.$t" >/dev/null 2>&1; rc=$?
  [ "$rc" = 3 ] && ok "$t-exhausted-laeuft" || no "$t-exhausted-laeuft" "rc=$rc"
  "$LYXC" --std-path="$ROOT" --target="$t" f.lyx -o "f.$t" >/dev/null 2>&1; $Q "./f.$t" >/dev/null 2>&1; rc=$?
  [ "$rc" != 0 ] && ok "$t-limit-bricht-ab" || no "$t-limit-bricht-ab" "rc=0"
done
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
