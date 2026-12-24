#!/usr/bin/env bash
# tests/lyxos_opcode_3455_test.sh — #3455: Der lyxos-Emitter schrieb fuer IR-Opcode 154
# (IRO_MOVE) kein Muster, sondern 0xCC (INT3) ins Erzeugnis. ir_lower emittierte damals IRO_MOVE
# fuer `a.data` auf ein parallel Array; der Fehler zeigte sich erst beim Ausfuehren auf
# LyxOS. Gemessen wird die WIRKUNG am Erzeugnis: die Anzahl der 0xCC-Bytes im Programm
# mit `a.data` darf die der Kontrolle ohne diesen Zugriff nicht uebersteigen (vorher ein Byte mehr).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/daten.lyx" <<'EOF2'
import std.io;
fn main(): int64 {
  var a: parallel Array<int64> = parallel Array<int64>(5);
  var d: int64 := a.data as int64;
  if d != 0 { PrintStrLn("ok"c); } else { PrintStrLn("nil"c); }
  return 0;
}
EOF2
cat > "$TMP/kontrolle.lyx" <<'EOF2'
import std.io;
fn main(): int64 {
  var a: parallel Array<int64> = parallel Array<int64>(5);
  var d: int64 := 0;
  if d != 0 { PrintStrLn("ok"c); } else { PrintStrLn("nil"c); }
  return 0;
}
EOF2

# zaehlt die 0xCC-Bytes der Nutzlast: ohne Block 0 (Metadaten mit Hashes) und ohne die
# 64-Byte-Koepfe der uebrigen 4096-Byte-Bloecke (Pruefsumme) -- beide enthalten zufaellig 0xCC.
cc_zahl() { od -An -v -tx1 -w1 "$1" | awk 'NR > 4096 && (NR-1)%4096 >= 64 && $1 == "cc"' | wc -l; }

for n in daten kontrolle; do
  if ! timeout 300 "$LYXC" --std-path="$ROOT" --target=lyxos "$TMP/$n.lyx" -o "$TMP/$n.out" >"$TMP/$n.log" 2>&1; then
    nok "$n: lyxos-Uebersetzung bricht ab ($(grep -i error "$TMP/$n.log" | head -1))"
  elif [ "$(head -c4 "$TMP/$n.out")" != "LYX!" ]; then
    nok "$n: kein LYX!-Container"
  else
    ok "$n: lyxos-Uebersetzung liefert LYX!-Container"
  fi
done

if [ -f "$TMP/daten.out" ] && [ -f "$TMP/kontrolle.out" ]; then
  cd_d=$(cc_zahl "$TMP/daten.out"); cd_k=$(cc_zahl "$TMP/kontrolle.out")
  if [ "$cd_d" -le "$cd_k" ]; then ok "a.data erzeugt keine 0xCC mehr (0xCC: $cd_d, Kontrolle $cd_k)"
  else nok "a.data erzeugt INT3 statt IRO_MOVE (0xCC: $cd_d, Kontrolle $cd_k)"; fi
fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
