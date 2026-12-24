#!/usr/bin/env bash
# tests/feq_bits_4003_test.sh -- #4003: FeqBits/FeqFromBits ohne Heap.
# Zwei Seiten: die Bitmuster bleiben (NaN-Nutzlast, -0.0, Subnormale) und die
# beiden Funktionen rufen den Allokator nicht mehr (Zeit wird nicht geurteilt).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cat > "$TMP/p.lyx" <<'L'
import std.feq;
import std.io;
fn P(b: int64): void { PrintInt(FeqBits(FeqFromBits(b))); PrintStr(" "); }
fn main(): int64 {
  P(9221120237041090561);                 // NaN mit Nutzlast
  P(1);                                   // kleinste Subnormale
  P(0 - 9223372036854775807 - 1);         // -0.0
  PrintInt(FeqBits(1.5));
  return 0;
}
L
want="9221120237041090561 1 -9223372036854775808 4609434218613702656"
"$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" >/dev/null 2>&1 || { echo "FAIL uebersetzen"; exit 1; }
got="$(timeout 20 "$TMP/p")"
if [ "$got" = "$want" ]; then echo "PASS Bitmuster"; else echo "FAIL Bitmuster: $got"; FAIL=1; fi
if sed -n '/^pub fn FeqBits(/,/^}/p;/^pub fn FeqFromBits(/,/^}/p' "$ROOT/std/feq.lyx" | grep -q 'alloc('; then
  echo "FAIL FeqBits/FeqFromBits allozieren wieder"; FAIL=1
else echo "PASS ohne alloc"; fi
exit $FAIL
