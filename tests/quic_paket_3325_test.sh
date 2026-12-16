#!/usr/bin/env bash
# tests/quic_paket_3325_test.sh — std.net.quic: Paketschutz, Nonce, Abweisung (#3325).
#
# Vorher: QUICStreamRead entschluesselte per CTR und pruefte kein Tag; die
# Nonce wurde nie fortgeschrieben (offset blieb 0) und die Paketnummer war ein
# Byte. QUICConnect schickte ein Initial mit leerem CRYPTO-Frame.
# Gemessen in beiden Richtungen:
#   A1  unversehrtes Paket wird angenommen, Inhalt bitgleich;
#   A2  je ein verfaelschtes Byte in Kopf, PN, Chiffrat und Tag wird abgewiesen;
#   A3  1000 Pakete ueber zwei Streams einer Verbindung: PN 0..999, eindeutig;
#   A4  QUICConnect weist ab, sendet nichts, liefert eine Meldung.
# Loopback-UDP auf ephemerem Port (bind 0).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

SRC="$ROOT/tests/net/quic_3325.lyx"
if ! (ulimit -v 4000000; "$LYXC" "$SRC" --std-path="$ROOT" -o "$TMP/quic" >"$TMP/compile.log" 2>&1); then
  no "Uebersetzung" "$(tail -3 "$TMP/compile.log")"
  echo "=== $PASS PASS, $FAIL FAIL ==="; exit 1
fi

out="$(ulimit -v 4000000; timeout 60 "$TMP/quic" 2>&1)"
rc=$?
[ "$rc" -ge 128 ] && no "Lauf" "rc=$rc (Signal)"

grep -q "^A1 unversehrt angenommen: OK$"                                  <<<"$out" && ok "A1 unversehrtes Paket angenommen (Gegenseite)" || no "A1" "$out"
grep -q "^A2 verfaelschtes Byte (Kopf/PN/Chiffrat/Tag) abgewiesen: OK$"   <<<"$out" && ok "A2 Kopf/PN/Chiffrat/Tag verfaelscht -> abgewiesen" || no "A2" "$out"
grep -q "^A3 1000 Pakete, Paketnummern fortlaufend und eindeutig: OK$"            <<<"$out" && ok "A3 1000 Nonces (PN) eindeutig ueber zwei Streams" || no "A3" "$out"
grep -q "^A4 QUICConnect abgewiesen: OK$"                                 <<<"$out" && ok "A4 QUICConnect weist mit Fehlerwert ab" || no "A4 Abweisung" "$out"
grep -q "^A4 nichts gesendet: OK$"                                        <<<"$out" && ok "A4 QUICConnect sendet nichts" || no "A4 Sendung" "$out"
grep -q "^A4 Meldung vorhanden: OK$"                                      <<<"$out" && ok "A4 Fehlermeldung vorhanden" || no "A4 Meldung" "$out"
grep -q "^A4 QUICDisconnect nach Abweisung ohne Absturz: OK$"        <<<"$out" && ok "A4 QUICDisconnect auf abgewiesene Verbindung: kein Absturz" || no "A4 Disconnect" "$out"

echo "=== $PASS PASS, $FAIL FAIL ==="
[ "$FAIL" -eq 0 ]
