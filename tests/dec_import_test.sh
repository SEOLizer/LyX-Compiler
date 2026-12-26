#!/usr/bin/env bash
# tests/dec_import_test.sh — #3701: @decision(exact) mit Wertfunktion aus einer
# importierten Unit und Stellen in Units. Die Grenze entsteht bei jeder
# Uebersetzung aus der Formel: aus dem Rumpf der Quell-Unit oder aus Art 20 der .lyu.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
P53=(--numeric-mode=precision --numeric-precision=53)

# modell <divisor>
modell() {
  printf '%s\n' '@numeric(mode: precision, bits: 53);' 'unit m;' 'pub type Raw = int64 range -1000..1000;' \
    '@accuracy(abs: 0.000001, rel: 0.0)' 'pub fn degrees(raw: Raw): f64 {' '  var x: num := raw as num;' \
    "  var d: num := $1;" '  return (x / d) as f64;' '}' > "$TMP/m.lyx"; }
cat > "$TMP/a.lyx" <<'E'
import m;
import std.io;
type R = int64 range -1000..1000;
fn main(): int64 {
  var i: int64 := 200;
  while (i < 410) {
    var r: R := i;
    @decision(exact) if (degrees(r) >= 20.3) { PrintInt(i); PrintStr("\n"c); return 0; }
    i := i + 1;
  }
  return 1;
}
E
# grenze <name> <erwartete Grenze>
grenze() {
  rm -f "$TMP/a"
  local out; out="$(cd "$TMP" && "$LYXC" a.lyx --std-path="$ROOT" -I "$TMP" --numeric-report -o a 2>&1)"
  local lauf; lauf="$("$TMP/a" 2>/dev/null)"
  if [ "$lauf" = "$2" ] && grep -q "\"rhs\":\"$2\"}" <<<"$out" && grep -q model_unit_identity <<<"$out"; then ok "$1: Grenze $2"
  else no "$1" "lauf=$lauf $(grep -E 'error|DEC|NUM' <<<"$out" | head -3)"; fi
}
modell 10; grenze "Divisor 10 aus Quell-Unit" 203
modell 20; grenze "Divisor 20, gleiche Signatur" 406

# Veraltete .lyu (Divisor 10) neben der Quelle (Divisor 20): die Quelle gilt.
modell 10
(cd "$TMP" && "$LYXC" m.lyx --std-path="$ROOT" --compile-unit --with-objcode -o m.lyu >/dev/null 2>&1)
[ -s "$TMP/m.lyu" ] || no "compile-unit" "keine m.lyu"
modell 20; grenze "veraltete .lyu neben der Quelle" 406

# Nur .lyu: die Formel (Art 20) stammt aus demselben Lauf wie ihr Code und
# wird neu geprueft.
modell 10
mv "$TMP/m.lyx" "$TMP/m.weg"
for div in 10:203 20:406; do
  modell "${div%:*}"
  (cd "$TMP" && "$LYXC" m.lyx --std-path="$ROOT" --compile-unit --with-objcode -o m.lyu >/dev/null 2>&1)
  mv "$TMP/m.lyx" "$TMP/m.weg"
  grenze "nur .lyu, Divisor ${div%:*}" "${div#*:}"
done
# Beschaedigte Formel: keine Grenze.
python3 -I -c 'import sys; p=sys.argv[1]; b=open(p,"rb").read(); assert b"var d: num" in b; open(p,"wb").write(b.replace(b"var d: num", b"var d; num"))' "$TMP/m.lyu"
rm -f "$TMP/a"
out="$(cd "$TMP" && "$LYXC" a.lyx --std-path="$ROOT" -I "$TMP" -o a 2>&1)"
if grep -qE "DEC002|NUM00" <<<"$out" && [ ! -e "$TMP/a" ]; then ok "beschaedigte Formel -> abgewiesen"; else no "beschaedigte Formel" "$(grep -E 'error|DEC|NUM' <<<"$out" | head -3)"; fi
rm -f "$TMP/m.lyu"

# Modell ohne Bereichsbeweis an der Stelle bleibt DEC004.
mv "$TMP/m.weg" "$TMP/m.lyx"
printf 'import m;\nfn main(): int64 { var v: int64 := 5000; @decision(exact) if (degrees(v) >= 20.3) { } return 0; }\n' > "$TMP/n.lyx"
out="$(cd "$TMP" && "$LYXC" n.lyx --std-path="$ROOT" -I "$TMP" -o aus 2>&1)"
if grep -q DEC004 <<<"$out"; then ok "Import ohne Bereich -> DEC004"; else no "Bereich" "$(grep -E 'error|DEC' <<<"$out" | head -3)"; fi

# Stelle IN einer importierten Unit (Wertfunktion derselben bzw. einer dritten Unit).
modell 10
printf '%s\n' 'unit s;' 'import m;' 'type R = int64 range -1000..1000;' 'pub fn an(i: int64): int64 {' '  var r: R := i;' \
  '  @decision(exact) if (degrees(r) >= 20.3) { return 1; }' '  return 0;' '}' > "$TMP/s.lyx"
printf '%s\n' 'import s;' 'import std.io;' 'fn main(): int64 {' '  PrintInt(an(202)); PrintInt(an(203)); PrintStr("\n"c); return 0;' '}' > "$TMP/n.lyx"
rm -f "$TMP/aus"
out="$(cd "$TMP" && "$LYXC" n.lyx --std-path="$ROOT" -I "$TMP" --numeric-report -o aus 2>&1)"
if [ "$("$TMP/aus" 2>/dev/null)" = "01" ] && grep -q '"rhs":"203"}' <<<"$out"; then ok "Stelle in importierter Unit (x86)"
else no "Stelle in Unit" "$(grep -E 'error|DEC|NUM' <<<"$out" | head -3)"; fi
. "$ROOT/tests/lib/qemu.sh"
for fall in "arm64|$QEMU_ARM64" "riscv64|$QEMU_RISCV64"; do
  a="${fall%|*}"; q="${fall#*|}"
  rm -f "$TMP/aus"
  out="$(cd "$TMP" && "$LYXC" n.lyx --std-path="$ROOT" -I "$TMP" --target=linux-$a --numeric-report -o aus 2>&1)"
  [ -n "$q" ] || { echo "HINWEIS $a: kein qemu, nicht gemessen"; continue; }
  if [ "$("$q" "$TMP/aus" 2>/dev/null)" = "01" ] && grep -q '"rhs":"203"}' <<<"$out"; then ok "Stelle in importierter Unit ($a)"
  else no "Stelle in Unit $a" "$("$q" "$TMP/aus" 2>&1 | head -2) $(grep -E 'error|DEC' <<<"$out" | head -3)"; fi
done
# Abweisung in einer Unit: der Fehler nennt die Unit.
printf '%s\n' 'unit s;' 'import m;' 'pub fn an(i: int64): int64 {' '  @decision(exact) if (degrees(i) >= 20.3) { return 1; }' '  return 0;' '}' > "$TMP/s.lyx"
out="$(cd "$TMP" && "$LYXC" n.lyx --std-path="$ROOT" -I "$TMP" -o aus 2>&1)"; rc=$?
if [ $rc -ne 0 ] && grep -q DEC004 <<<"$out" && grep -q 'in Unit s' <<<"$out"; then ok "Unit-Stelle ohne Bereich -> DEC004 mit Unit"
else no "Unit-Stelle Fehler" "rc=$rc $(grep -E 'error|DEC|Unit' <<<"$out" | head -3)"; fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
