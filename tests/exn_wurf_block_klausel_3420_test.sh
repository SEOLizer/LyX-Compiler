#!/usr/bin/env bash
# tests/exn_wurf_block_klausel_3420_test.sh — #3420 (2): ein Struct-Wurf, den eine
# Klausel OHNE Struct-Typ faengt (`catch (e)`), gibt seinen Nutzlast-Block zurueck.
#
# Vorher (x86_64): der Block kam aus der Freiliste/dem Bump-Bereich und wurde nur
# von einer Klausel mit Struct-Typ zurueckgegeben -- 3 Mio. Wuerfe eines 64-Byte-
# Structs unter ulimit -v 150 MB brachen mit "Speicheranforderung fehlgeschlagen"
# ab. Gemessen wird die WIRKUNG: der Lauf kommt durch (Summe), und Werte typisierter
# Faenge dazwischen bleiben richtig (kein doppelt vergebener Block).
# Gegenseite: ein int64-Wurf (kein Block) und typisierte Faenge bleiben richtig.
# Nur x86_64: auf dem IR-Weg (arm64/riscv) bleibt das Leck an der Struct-Local-Arena
# (#2157), siehe #3420 (1).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/a.lyx" <<'EOF'
type Fehler = struct { code: int64; a: int64; b: int64; c: int64; d: int64; e: int64; f: int64; g: int64; };
type Klein = struct { x: int64; y: int64; };
fn wirf(i: int64) {
  var x: Fehler;
  x.code := i; x.g := i * 2;
  throw x;
}
fn wirfK(i: int64) {
  var k: Klein;
  k.x := i; k.y := i + 1;
  throw k;
}
fn main(): int64 {
  var n: int64 := 0;
  var s: int64 := 0;
  for i := 1 to 3000000 {
    try { wirf(i); } catch (e) { n := n + 1; }
    // dazwischen ein typisierter Fang: der Block, den die Klausel oben
    // zurueckgab, darf hier nicht doppelt vergeben sein
    try { wirfK(i); } catch (k: Klein) { s := s + k.x + k.y; }
    try { throw i; } catch (z: int64) { s := s + z; }
    try { wirf(i); } catch (q: Klein) { s := 0 - 1; } catch (e2) { n := n + 1; }
  }
  PrintLn(StrFromInt(n));
  PrintLn(StrFromInt(s));
  return 0;
}
EOF
# n = 6 Mio.; s = Summe(2i+1) + Summe(i) = 3 * Summe(i) + 3 Mio. (Summe(i) = 4500001500000)
SOLL="6000000|13500007500000|"
if ( cd "$TMP" && timeout 240 "$LYXC" --std-path="$ROOT" a.lyx -o "$TMP/a" ) >"$TMP/a.log" 2>&1; then
  aus="$( ( ulimit -v 150000; "$TMP/a" ) 2>&1 | tr '\n' '|')"
  if [ "$aus" = "$SOLL" ]; then ok "6 Mio. Struct-Wuerfe ueber catch (e) unter 150 MB, typisierte Faenge dazwischen: [$aus]"
  else nok "[$aus] statt [$SOLL]"; fi
else nok "uebersetzt nicht: $(head -c 200 "$TMP/a.log")"; fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
