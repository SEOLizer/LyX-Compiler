#!/usr/bin/env bash
# tests/effekt_luecken_test.sh -- Luecken der Effekt- und Capability-Analyse
# (#3663): was am Erzeugnis passiert, steht auch in --effects.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
bau() { printf '%s\n' "$2" > "$TMP/$1.lyx"
  (cd "$TMP" && timeout 120 "$LYXC" "$1.lyx" -I u --std-path="$ROOT" --effects -o "$1" > "$1.eff" 2>&1); }
menge() {
  bau "$1" "$2"
  local ist; ist="$(grep '^Effektmenge:' "$TMP/$1.eff")"
  if [ "$ist" = "Effektmenge: {$3}" ]; then ok "$1: {$3}"; else nok "$1: erwartet {$3}, ist: $ist"; fi
}

# Zweites @capabilities an derselben Deklaration: Fehler statt still verworfen.
for fall in '@capabilities([fs.read])
@capabilities([system.exit])
fn main(): int64 { return 0; }' \
  'type K = class {
  @capabilities([fs.read])
  @capabilities([system.exit])
  fn m(): void { }
};
fn main(): int64 { return 0; }'; do
  bau doppelt "$fall"
  if [ $? -ne 0 ] && grep -q 'CDC005' "$TMP/doppelt.eff"; then ok "doppeltes @capabilities ist CDC005"
  else nok "doppeltes @capabilities: $(head -3 "$TMP/doppelt.eff")"; fi
done

exit $FAIL
