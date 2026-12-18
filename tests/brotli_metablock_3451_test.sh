#!/usr/bin/env bash
# tests/brotli_metablock_3451_test.sh -- #3451: Metadaten-Block (MNIBBLES = 3,
# RFC 7932 §9.2) beendete BrotliDecompress still mit 0 Bytes und ohne Fehler.
#
# Strom 0c 08 00 08 41 42 03 (WBITS=16): leerer Metadaten-Block, danach ein
# unkomprimierter Block "AB", ISLAST/ISLASTEMPTY. Sollwert: 2 Bytes "AB".
# Gegenprobe: dasselbe mit gesetztem reservierten Bit (0x1c) muss als Fehler
# zurueckkommen, nicht als Erfolg.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/m.lyx" <<'EOF'
import std.io;
import std.brotli;
fn run(src: int64): int64 {
  var out: int64 := alloc(64);
  var r: int64 := BrotliDecompress(src, 7, out, 64);
  PrintStr("r="c); PrintInt(r);
  if (r > 0) {
    PrintStr(" "c); PrintInt(peek8(out) & 255);
    PrintStr(" "c); PrintInt(peek8(out + 1) & 255);
  }
  PrintStr("\n"c);
  return r;
}
pub fn main(argc: int64, argv: pchar): int64 {
  var a: int64 := alloc(16);
  poke8(a + 0, 0x0c); poke8(a + 1, 0x08); poke8(a + 2, 0x00); poke8(a + 3, 0x08);
  poke8(a + 4, 0x41); poke8(a + 5, 0x42); poke8(a + 6, 0x03);
  run(a);
  var b: int64 := alloc(16);
  poke8(b + 0, 0x1c); poke8(b + 1, 0x08); poke8(b + 2, 0x00); poke8(b + 3, 0x08);
  poke8(b + 4, 0x41); poke8(b + 5, 0x42); poke8(b + 6, 0x03);
  run(b);
  return 0;
}
EOF

if ! "$LYXC" --std-path=. "$TMP/m.lyx" -o "$TMP/m" > "$TMP/m.log" 2>&1; then
  nok "uebersetzt nicht -- $(grep -m1 -i error "$TMP/m.log")"
else
  OUT="$(timeout 10 "$TMP/m")"
  RC=$?
  L1="$(echo "$OUT" | sed -n 1p)"
  L2="$(echo "$OUT" | sed -n 2p)"
  if [ "$L1" = "r=2 65 66" ]; then
    ok "#3451: Metadaten-Block wird uebersprungen, 'AB' kommt heraus (r=2)"
  else
    nok "#3451: erwartet 'r=2 65 66', war '$L1' (rc=$RC)"
  fi
  if [ "$L2" = "r=-1" ]; then
    ok "#3451: gesetztes reserviertes Bit im Metadaten-Block wird als Fehler gemeldet"
  else
    nok "#3451: reserviertes Bit: erwartet 'r=-1', war '$L2'"
  fi
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
