#!/usr/bin/env bash
# tests/mcdc_namen_3289_test.sh -- #3289 Punkt 1: der MC/DC-Bericht nennt die Bedingung im Klartext
# ("[m > 1]"), nicht nur den Index. Gemessen wird der TEXT je Bedingung aus einer Entscheidung mit
# Namen, Zahlen, Feld, Index, Aufruf, Verneinung und geklammertem Ausdruck (Handrechnung unten).
# Gegenseite: eine .mcdc OHNE Namensbereich (Format bis 1.3.6C: blen == 64 + Bitmap) bleibt lesbar und
# der Bericht haengt dann keine Namen an; ein beschaedigter Namensbereich wird laut abgelehnt; Laeufe
# mit abweichenden Namen sind nicht vereinigbar.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/p.lyx" <<'LYX'
struct P { x: int64; }
fn f(a: int64): int64 { return a; }
fn main(): int64 {
  var m: int64 := GetArgC() - 1;
  var p: P;
  p.x := m;
  var arr: [4]int64 := [1, 2, 3, 4];
  var r: int64 := 0;
  if ((m > 1 && p.x != 0) || f(m) == 2 || arr[1] < -5 || !(m == 7) || (m + 1) * 2 == 9) { r := 1; }
  return r;
}
LYX
"$LYXC" --std-path="$ROOT" --target=linux --mcdc-laufzeit "$TMP/p.lyx" -o "$TMP/p" >"$TMP/p.err" 2>&1 || { no uebersetzen "$(head -c 200 "$TMP/p.err")"; echo "PASS=$PASS FAIL=$FAIL"; exit 1; }
( cd "$TMP" && ./p a b >/dev/null 2>&1 )
"$LYXC" --mcdc-bericht="$TMP/b.txt" "$TMP/p.mcdc" >/dev/null 2>&1 || { no bericht "Exit != 0"; echo "PASS=$PASS FAIL=$FAIL"; exit 1; }

# Handrechnung: Blaetter in Auswertungsreihenfolge. Text aus dem Baum: Leerzeichen um Rechenzeichen, jede
# verschachtelte Rechnung in Klammern (der Baum kennt die Quellklammern nicht, nur die Bindung).
i=0
for want in "m > 1" "p.x != 0" "f(m) == 2" "arr[1] < -5" "!(m == 7)" "((m + 1) * 2) == 9"; do
  if grep -qF "Bedingung $i:" "$TMP/b.txt" && grep "Bedingung $i:" "$TMP/b.txt" | grep -qF "[$want]"; then ok "name-$i"
  else no "name-$i" "erwartet [$want]: $(grep "Bedingung $i:" "$TMP/b.txt" | head -1)"; fi
  i=$((i+1))
done

# Gegenseite 1: Datei im alten Format (ohne Namen) -- Namen weg, blen und CRC-32 neu
python3 -I - "$TMP/p.mcdc" "$TMP/alt.mcdc" <<'PY'
import struct, sys, zlib
d = open(sys.argv[1], 'rb').read(); arena = d[:-4]; out = bytearray(arena[:8]); o = 8
while o + 64 <= len(arena):
    blen = struct.unpack_from('<I', arena, o + 12)[0]
    if blen == 0: break
    n = struct.unpack_from('<I', arena, o + 8)[0]
    want = max(8, (1 << (2 * n + 1)) // 8)
    blk = bytearray(arena[o:o + 64 + want]); struct.pack_into('<I', blk, 12, 64 + want)
    out += blk; o += blen
open(sys.argv[2], 'wb').write(bytes(out) + struct.pack('<I', zlib.crc32(bytes(out)) & 0xffffffff))
PY
"$LYXC" --mcdc-bericht="$TMP/a.txt" "$TMP/alt.mcdc" >/dev/null 2>&1; rc=$?
if [ $rc = 0 ] && grep -q "Bedingung 0: NICHT abgedeckt" "$TMP/a.txt" && ! grep -q '\[' "$TMP/a.txt"; then ok altes-format-ohne-namen
else no altes-format-ohne-namen "rc=$rc $(head -c 200 "$TMP/a.txt" 2>/dev/null)"; fi

# Gegenseite 2: Namensbereich beschaedigt (zweiter Name ohne NUL bis Blockende) -> laut abgelehnt
python3 -I - "$TMP/p.mcdc" "$TMP/kaputt.mcdc" <<'PY'
import struct, sys, zlib
d = open(sys.argv[1], 'rb').read(); arena = bytearray(d[:-4]); o = 8
blen = struct.unpack_from('<I', arena, o + 12)[0]; n = struct.unpack_from('<I', arena, o + 8)[0]
want = max(8, (1 << (2 * n + 1)) // 8)
for i in range(64 + want, blen): arena[o + i] = 0x41      # keine NUL mehr im Namensbereich
open(sys.argv[2], 'wb').write(bytes(arena) + struct.pack('<I', zlib.crc32(bytes(arena)) & 0xffffffff))
PY
"$LYXC" --mcdc-bericht="$TMP/k.txt" "$TMP/kaputt.mcdc" >"$TMP/k.out" 2>&1; rc=$?
if [ $rc != 0 ] && grep -q "Namensbereich" "$TMP/k.out" && [ ! -f "$TMP/k.txt" ]; then ok namensbereich-kaputt-abgelehnt
else no namensbereich-kaputt-abgelehnt "rc=$rc $(head -c 160 "$TMP/k.out")"; fi

# Gegenseite 3: gleiche Entscheidung, andere Namen (anderes Programm gleicher Form) -> nicht vereinigbar
sed 's/(m + 1) \* 2 == 9/(m + 1) * 2 == 8/' "$TMP/p.lyx" > "$TMP/q.lyx"
"$LYXC" --std-path="$ROOT" --target=linux --mcdc-laufzeit "$TMP/q.lyx" -o "$TMP/q" >/dev/null 2>&1
( cd "$TMP" && ./q a >/dev/null 2>&1 )
"$LYXC" --mcdc-bericht="$TMP/v.txt" "$TMP/p.mcdc" "$TMP/q.mcdc" >"$TMP/v.out" 2>&1; rc=$?
if [ $rc != 0 ] && grep -q "nicht aus derselben Uebersetzung" "$TMP/v.out"; then ok andere-namen-nicht-vereinigbar
else no andere-namen-nicht-vereinigbar "rc=$rc $(head -c 160 "$TMP/v.out")"; fi
echo "PASS=$PASS FAIL=$FAIL"; [ "$FAIL" -eq 0 ]
