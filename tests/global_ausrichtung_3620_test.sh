#!/usr/bin/env bash
# tests/global_ausrichtung_3620_test.sh — #3620: Globale Variablen sind 8-Byte-ausgerichtet.
# Ein unausgerichtetes Global ueber einer Cachezeilengrenze macht jedes `lock` darauf zum
# Split Lock (Intel-VM: std.rt 60-fach langsamer). Gemessen wird die Adresse am Lauf, mit
# ungerade langen Zeichenketten davor.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/g.lyx" <<'L'
var a: int64 := 0;
var s: pchar := "abc"c;
var b: int64 := 0;
var t: pchar := "defgh"c;
var c: int64 := 0;
fn main(): int64 {
  PrintStr("x"c);
  PrintInt(((@a) | (@b) | (@c)) & 7);
  return 0;
}
L
if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/g.lyx" -o "$TMP/g") >"$TMP/log" 2>&1 && [ "$("$TMP/g")" = "x0" ]; then
  echo "PASS Globals 8-Byte-ausgerichtet"; echo "--- 1 PASS, 0 FAIL"
else
  echo "FAIL Globals unausgerichtet oder Bau gescheitert: $("$TMP/g" 2>/dev/null) $(tail -1 "$TMP/log")"; echo "--- 0 PASS, 1 FAIL"; exit 1
fi
