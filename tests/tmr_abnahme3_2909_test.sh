#!/usr/bin/env bash
# tests/tmr_abnahme3_2909_test.sh -- #2909 Abnahme 3: ungeschuetzte Weitergabe eines
# @redundant-Namens. Nur unter --verify-tmr ein Fehler (Exit 1, Quellzeile); ohne den Schalter
# bleibt der Erzeugnis-Code byte-gleich zum Referenzcompiler. Ausnahme: is_tmr (TMR-Schnittstelle).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
SEED="${SEED:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# uebersetze NAME QUELLE SCHALTER...  -> setzt RC und ERR
uebersetze() {
  local name="$1" src="$2"; shift 2
  printf '%s\n' "$src" > "$TMP/$name.lyx"
  "$LYXC" --std-path="$ROOT" --target=linux "$@" "$TMP/$name.lyx" -o "$TMP/$name" >"$TMP/$name.out" 2>"$TMP/$name.err"
  RC=$?; ERR="$(cat "$TMP/$name.err")"
}

RET='fn main(): int64 {
  @redundant var k: int64 := 5;
  var j: int64 := k;
  return k;
}'
PL='import src.std.io;
fn main(): int64 {
  @redundant var k: int64 := 5;
  PrintLn(k);
  return 0;
}'
FN='fn g(x: int64): int64 {
  return x + 1;
}
fn main(): int64 {
  @redundant var k: int64 := 5;
  var r: int64 := g(k);
  return r;
}'
TMRAPI='fn main(): int64 {
  @redundant var k: int64 := 5;
  k := k + 1;
  var r: int64 := 0;
  if is_tmr(k) { r := 7; }
  return r;
}'
FREI='fn main(): int64 {
  @redundant var k: int64 := 5;
  var r: int64 := k + 1;
  return r;
}'

# 1. return k: Fehler, Quellzeile 4
uebersetze ret "$RET" --verify-tmr
if [ "$RC" = 1 ] && echo "$ERR" | grep -q "error: --verify-tmr: @redundant-Variable k wird ungeschuetzt zurueckgegeben (Zeile 4)"; then ok "return-fehler-zeile"; else no "return-fehler-zeile" "rc=$RC err=$(echo "$ERR" | head -c 200)"; fi

# 2. PrintLn(k): Fehler (Builtin), Zeile 4
uebersetze pl "$PL" --verify-tmr
if [ "$RC" = 1 ] && echo "$ERR" | grep -q "wird ungeschuetzt an PrintLn uebergeben (Zeile 4)"; then ok "printlnarg-fehler"; else no "printlnarg-fehler" "rc=$RC err=$(echo "$ERR" | head -c 200)"; fi

# 3. g(k) auf eine Benutzerfunktion, auch wenn sie klein ist (Inline-Pfad): Fehler, Zeile 6
uebersetze fn "$FN" --verify-tmr
if [ "$RC" = 1 ] && echo "$ERR" | grep -q "wird ungeschuetzt an g uebergeben (Zeile 6)"; then ok "userarg-fehler-inline"; else no "userarg-fehler-inline" "rc=$RC err=$(echo "$ERR" | head -c 200)"; fi

# 4. is_tmr(k) ist die Schnittstelle und bleibt erlaubt
uebersetze tapi "$TMRAPI" --verify-tmr
if [ "$RC" = 0 ]; then ok "is_tmr-erlaubt"; else no "is_tmr-erlaubt" "rc=$RC err=$(echo "$ERR" | head -c 200)"; fi

# 5. Gegenseite: Lesen in einem Ausdruck (k + 1) ist geschuetzt und bleibt ohne Fehler
uebersetze frei "$FREI" --verify-tmr
if [ "$RC" = 0 ]; then ok "ausdruck-erlaubt"; else no "ausdruck-erlaubt" "rc=$RC err=$(echo "$ERR" | head -c 200)"; fi

# 6. Ohne --verify-tmr: dieselben Programme uebersetzen, Erzeugnis byte-gleich zum Referenzcompiler
for prog in ret pl fn; do
  src=""; case $prog in ret) src="$RET";; pl) src="$PL";; fn) src="$FN";; esac
  uebersetze "n_$prog" "$src"
  rc_new=$RC
  "$SEED" --std-path="$ROOT" --target=linux "$TMP/n_$prog.lyx" -o "$TMP/seed_$prog" >/dev/null 2>&1
  rc_seed=$?
  if [ "$rc_new" = 0 ] && [ "$rc_seed" = 0 ] && cmp -s "$TMP/n_$prog" "$TMP/seed_$prog"; then ok "normal-byte-gleich-$prog"; else no "normal-byte-gleich-$prog" "rc_new=$rc_new rc_seed=$rc_seed"; fi
done

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
