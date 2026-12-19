#!/bin/bash
# #3613: `array<array<int64>>` ergab "expected >, got >>". Der Lexer liest das
# Ende einer verschachtelten Typargumentliste als EIN Token `>>`; nur
# _gtExpectGt zerlegt es. Die Typsites des Parsers (array, Map, Set, Ringbuf,
# Typargumente) riefen dagegen Expect(TK_GT) auf und scheiterten am `>>`.
#
# Gemessen wird die WIRKUNG: der Programmlauf liefert den Wert. Gegenprobe:
# `>>` als Schiebeoperator bleibt Schiebeoperator (64 >> 3 = 8), und die
# bekannte Form Box<Box<int64>> laeuft weiter (9).

cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS + 1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL + 1)); }

# lauf NAME ERWARTET QUELLE: uebersetzen, ausfuehren, Rueckgabewert pruefen.
lauf() {
  local name="$1" erwartet="$2"
  cat > "$TMP/$name.lyx"
  if ! $LYXC "$TMP/$name.lyx" -o "$TMP/$name" > "$TMP/$name.log" 2>&1; then
    no "$name: uebersetzt nicht: $(grep -m1 -i error "$TMP/$name.log")"
    return
  fi
  "$TMP/$name"; local rc=$?
  if [ "$rc" = "$erwartet" ]; then ok "$name: Rueckgabewert $rc"
  else no "$name: Rueckgabewert $rc statt $erwartet"; fi
}

lauf verschachtelt_array 4 <<'LYXEOF'
fn main(): int64 {
  var a: array<array<int64>>;
  var x: int64 := 16;
  return x >> 2;
}
LYXEOF

lauf verschachtelt_map 8 <<'LYXEOF'
fn main(): int64 {
  var m: Map<int64, array<int64>>;
  var x: int64 := 64;
  return x >> 3;
}
LYXEOF

lauf box_box 9 <<'LYXEOF'
type Box<T> = struct { v: T; }
fn main(): int64 {
  var b: Box<Box<int64>>;
  b.v.v := 9;
  return b.v.v;
}
LYXEOF

echo "generic_shr: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
