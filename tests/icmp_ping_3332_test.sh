#!/usr/bin/env bash
# tests/icmp_ping_3332_test.sh — std.net.socket.ICMPPing (#3332).
#
# Vorher: der Rumpf schrieb auf Adresse 0 (destAddr := 0) und las nie eine
# Antwort. Jetzt ein Ping-Socket mit Frist und Antwortpruefung. Gemessen wird
# in beiden Richtungen:
#   A. Loopback wird beantwortet (RTT >= 0).
#   B. Ohne Antwort (192.0.2.1) kommt ein Fehlerwert, und die Frist wird
#      eingehalten — gemessen an der verstrichenen Zeit, nicht am Rueckgabewert.
#   C. Der Loopback-Lauf bleibt unter 5 s (kein Haengen).
# Ist die Route nach 192.0.2.1 fehlt (ENETUNREACH sofort), faellt B rot aus:
# das ist dann ein Umgebungsbefund, kein Fehler im Code.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

SRC="$ROOT/tests/net/icmp_ping_3332.lyx"
if ! (ulimit -v 4000000; "$LYXC" "$SRC" --std-path="$ROOT" -o "$TMP/icmp" >"$TMP/compile.log" 2>&1); then
  no "Uebersetzung" "$(tail -3 "$TMP/compile.log")"
  echo "=== $PASS PASS, $FAIL FAIL ==="; exit 1
fi

out="$(ulimit -v 4000000; timeout 30 "$TMP/icmp" 2>&1)"
rc=$?
[ "$rc" -ge 128 ] && no "Lauf" "rc=$rc (Signal)"

grep -q "^A loopback: OK$"  <<<"$out" && ok "A Loopback-Echo wird beantwortet" || no "A Loopback-Echo" "$out"
grep -q "^B frist: OK$"     <<<"$out" && ok "B Frist eingehalten, Fehlerwert ohne Antwort" || no "B Frist" "$out"
grep -q "^C schnell: OK$"   <<<"$out" && ok "C Loopback unter 5 s" || no "C Laufzeit" "$out"

echo "=== $PASS PASS, $FAIL FAIL ==="
[ "$FAIL" -eq 0 ]
