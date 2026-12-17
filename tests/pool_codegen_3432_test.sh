#!/usr/bin/env bash
# tests/pool_codegen_3432_test.sh — #3432 (1), x86_64: StrNew, `new` und das leere
# Array im pool-Block holen ihren Speicher aus alloc() und gehen damit beim Ende des
# Blocks zurueck. Vorher ging StrNew an der Arena des Blocks vorbei: 1 Mio. Aufrufe
# zu je 200 Byte belegten 200 MB und brachen unter 150 MB mit "Speicheranforderung
# fehlgeschlagen (mmap)" ab. Gemessen wird die WIRKUNG: der Lauf kommt unter der
# Grenze durch, und der frische Puffer ist genullt (kein Rest aus einer Vorrunde).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/a.lyx" <<'EOF2'
import std.alloc;
type P = struct { x: int64; y: int64; z: int64; w: int64; };
fn main(): int64 {
  var s: int64 := 0;
  var kaputt: int64 := 0;
  for i := 0 to 999999 {
    pool {
      var b: pchar := StrNew(200);
      if (peek8(b + 199) != 0) { kaputt := kaputt + 1; }
      poke8(b + 199, 1);
      var p: P := new P();
      if (p.w != 0) { kaputt := kaputt + 1; }
      p.x := i;
      var e: array<int64> := [];
      s := s + peek8(b) + p.x - i + len(e);
    }
  }
  PrintLn(StrFromInt(s));
  PrintLn(StrFromInt(kaputt));
  return 0;
}
EOF2
# s = 0 (peek8 am frischen Puffer), kaputt = 0 (Nullung wirkt, Objekt genullt)
SOLL="0|0|"
if ( cd "$TMP" && timeout 240 "$LYXC" --std-path="$ROOT" a.lyx -o "$TMP/a" ) >"$TMP/a.log" 2>&1; then
  aus="$( ( ulimit -v 150000; timeout 200 "$TMP/a" ) 2>&1 | tr '\n' '|')"
  if [ "$aus" = "$SOLL" ]; then ok "pool: StrNew/new/leeres Array unter 150 MB, Puffer genullt: [$aus]"
  else nok "[$aus] statt [$SOLL]"; fi
else nok "uebersetzt nicht: $(head -c 200 "$TMP/a.log")"; fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
