#!/usr/bin/env bash
# tests/literal_puffer_3454_test.sh -- #3454: HashSHA3_256Hex und FormatDecimal
# schrieben in ein String-LITERAL. Jeder Aufruf gab denselben Zeiger zurueck;
# ein frueheres Ergebnis wurde vom naechsten ueberschrieben.
#
# Messung: erstes Ergebnis wird NACH dem zweiten Aufruf erneut gelesen. Sollwert
# ist der Wert des ersten Aufrufs (SHA3-256 aus python3 hashlib als Referenz,
# FormatDecimal gegen den Literalwert). Vor dem Fix stand bei beiden der Wert
# des zweiten Aufrufs.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/l.lyx" <<'EOF'
import std.io;
import std.hash;
import std.geo;
pub fn main(argc: int64, argv: pchar): int64 {
  var a: pchar := HashSHA3_256Hex("a"c);
  var b: pchar := HashSHA3_256Hex("b"c);
  PrintStr(a); PrintStr("\n"c);
  PrintStr(b); PrintStr("\n"c);
  var x: pchar := FormatDecimal(52500000);
  var y: pchar := FormatDecimal(13400000);
  PrintStr(x); PrintStr("\n"c);
  PrintStr(y); PrintStr("\n"c);
  return 0;
}
EOF

if ! "$LYXC" --std-path=. "$TMP/l.lyx" -o "$TMP/l" > "$TMP/l.log" 2>&1; then
  nok "uebersetzt nicht -- $(grep -m1 -i error "$TMP/l.log")"
else
  OUT="$(timeout 10 "$TMP/l")"
  ERW_A="$(python3 -c 'import hashlib;print(hashlib.sha3_256(b"a").hexdigest())')"
  ERW_B="$(python3 -c 'import hashlib;print(hashlib.sha3_256(b"b").hexdigest())')"
  # Reihenfolge: a (nach dem Aufruf von b gelesen), b, x (nach y gelesen), y
  L_A="$(echo "$OUT" | sed -n 1p)"
  L_B="$(echo "$OUT" | sed -n 2p)"
  L_X="$(echo "$OUT" | sed -n 3p)"
  L_Y="$(echo "$OUT" | sed -n 4p)"
  if [ "$L_A" = "$ERW_A" ] && [ "$L_B" = "$ERW_B" ]; then
    ok "#3454: HashSHA3_256Hex: erstes Ergebnis bleibt nach dem zweiten Aufruf erhalten"
  else
    nok "#3454: HashSHA3_256Hex ueberschrieben: a='$L_A' (erwartet $ERW_A)"
  fi
  if [ "$L_X" = "52.500000" ] && [ "$L_Y" = "13.400000" ]; then
    ok "#3454: FormatDecimal: erstes Ergebnis bleibt erhalten (52.500000)"
  else
    nok "#3454: FormatDecimal ueberschrieben: x='$L_X' (erwartet 52.500000)"
  fi
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
