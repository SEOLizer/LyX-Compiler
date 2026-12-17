#!/usr/bin/env bash
# tests/hashmap_remove_3422_test.sh — #3422: HashMap.Remove (src/std/map.lyx) riss bei linearem
# Sondieren die Kette ab: der Folgeschluessel einer Kollision war nach dem Loeschen des
# Vorgaengers nicht mehr auffindbar. Jetzt Grabstein. Gemessen wird die WIRKUNG mit sechs
# Schluesseln, die garantiert im selben Bucket landen (Auswahl ueber HashString selbst):
# Folgeschluessel bleiben auffindbar, der geloeschte nicht, Wiedereinfuegen zaehlt neu,
# und 2000 Loesch-/Einfuegerunden fuellen die Tabelle nicht mit Grabsteinen voll.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/m.lyx" <<'LYX'
import src.std.map;
import src.std.alloc;
fn key(i: int64): int64 {
  var k: int64 := alloc(8);
  poke8(k, 107); poke8(k + 1, 48 + i / 100); poke8(k + 2, 48 + (i / 10) % 10); poke8(k + 3, 48 + i % 10);
  return k;
}
fn main(): int64 {
  var bad: int64 := 0;
  var ks: int64 := alloc(64);
  var n: int64 := 0;
  var c: int64 := 0;
  while (c < 900 and n < 6) {
    var k: int64 := key(c);
    if ((HashString(k, 4) & 15) == 0) { poke64(ks + n * 8, k); n += 1; }
    c += 1;
  }
  if (n < 6) { return 99; }
  var m: int64 := map_new(16);
  var i: int64 := 0;
  while (i < 6) { map_set(m, peek64(ks + i * 8), 4, 100 + i); i += 1; }
  if (not map_remove(m, peek64(ks + 8), 4)) { bad += 1; }
  i := 2;
  while (i < 6) { if (map_get(m, peek64(ks + i * 8), 4) != 100 + i) { bad += 2; } i += 1; }
  if (map_contains(m, peek64(ks + 8), 4)) { bad += 4; }
  if (map_remove(m, peek64(ks + 8), 4)) { bad += 8; }
  if (map_len(m) != 5) { bad += 16; }
  map_set(m, peek64(ks + 8), 4, 555);
  if (map_len(m) != 6) { bad += 32; }
  if (map_get(m, peek64(ks + 8), 4) != 555) { bad += 64; }
  if (map_get(m, peek64(ks + 40), 4) != 105) { bad += 128; }
  var r: int64 := 0;
  while (r < 2000) {
    var j: int64 := r % 6;
    map_remove(m, peek64(ks + j * 8), 4);
    map_set(m, peek64(ks + j * 8), 4, r);
    r += 1;
  }
  if (map_len(m) != 6) { bad += 256; }
  return bad;
}
LYX
(cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/m.lyx" -o "$TMP/m" >"$TMP/m.log" 2>&1) || { echo "FAIL uebersetzt nicht: $(head -3 "$TMP/m.log")"; exit 1; }
( ulimit -c 0; ulimit -v 4000000; timeout 60 "$TMP/m" ); rc=$?
if [ "$rc" = 0 ]; then echo "PASS HashMap.Remove haelt die Sondierkette (#3422)"; exit 0; fi
echo "FAIL HashMap.Remove: Bitmaske rc=$rc"; exit 1
