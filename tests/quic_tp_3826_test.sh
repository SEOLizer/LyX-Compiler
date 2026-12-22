#!/usr/bin/env bash
# tests/quic_tp_3826_test.sh -- #3826: Wertebereiche der Transportparameter der
# Gegenseite (RFC 9000 §18.2). Der Client MUSS mit TRANSPORT_PARAMETER_ERROR
# abbrechen, wenn max_udp_payload_size < 1200, ack_delay_exponent > 20,
# max_ack_delay >= 2^14, active_connection_id_limit < 2 oder
# initial_max_streams_* > 2^60. Beide Seiten gemessen: die GRENZWERTE selbst
# (20, 16383, 2, 1200, 2^60) muessen durchgehen -- sonst waere auch eine
# Fassung gruen, die alles Ungewoehnliche abweist.
# Gegenstelle: aioquic (tests/net/quic_3417_server.py, Modus tp:feld=wert).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
PY="${QUIC_PY:-python3}"
if ! "$PY" -c "import aioquic" 2>/dev/null; then
  echo "SKIP: aioquic fehlt ($PY) -- die Transportparameter-Bereiche sind NICHT gemessen (pip install -r requirements-ci.txt)"
  exit 0
fi
TMP="$(mktemp -d)"; SRV=""; trap '[ -n "$SRV" ] && kill $SRV 2>/dev/null; rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }
if ! (ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$ROOT/tests/net/quic_3417.lyx" -o "$TMP/q" >"$TMP/b.log" 2>&1); then
  no "uebersetzen" "$(grep -i error "$TMP/b.log" | head -3)"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
lauf() { # servermodus
  : > "$TMP/srv.log"
  "$PY" -u "$ROOT/tests/net/quic_3417_server.py" "$TMP" "$1" >"$TMP/srv.log" 2>&1 & SRV=$!
  local i port=""
  for i in $(seq 100); do port="$(sed -n 's/^PORT //p' "$TMP/srv.log")"; [ -n "$port" ] && break; sleep 0.1; done
  if [ -z "$port" ]; then no "Server $1" "$(tail -3 "$TMP/srv.log")"; OUT=""; kill $SRV 2>/dev/null; SRV=""; return; fi
  OUT="$( ulimit -v 4000000; timeout 60 "$TMP/q" "$port" "$TMP/ca.der" x 2>&1 )"
  local rc=$?
  [ "$rc" -lt 128 ] && [ "$rc" -ne 124 ] || no "Lauf $1" "rc=$rc"
  for i in $(seq 40); do grep -q '^ende ' "$TMP/srv.log" && break; sleep 0.1; done
  kill $SRV 2>/dev/null; wait $SRV 2>/dev/null; SRV=""
}
w() { echo "$OUT" | sed -n "s/^$1=//p" | head -1; }
gut() {
  lauf "tp:$1"
  [ "$(w connected)" = 1 ] && ok "$1: Grenzwert wird angenommen" || no "$1: Grenzwert" "connected=$(w connected) rc=$(w rc)"
}
schlecht() {
  lauf "tp:$1"
  if [ "$(w connected)" = 0 ] && [ "$(w rc)" = -304 ] && grep -q '^ende 0x8' "$TMP/srv.log"; then
    ok "$1: abgewiesen (Protokollfehler, TRANSPORT_PARAMETER_ERROR beim Server)"
  else no "$1: abgewiesen" "connected=$(w connected) rc=$(w rc) server: $(grep '^ende' "$TMP/srv.log")"; fi
}
gut ack_delay_exponent=20;            schlecht ack_delay_exponent=21
gut max_ack_delay=16383;              schlecht max_ack_delay=16384
gut active_connection_id_limit=2;     schlecht active_connection_id_limit=1
gut max_udp_payload_size=1200;        schlecht max_udp_payload_size=1199
gut initial_max_streams_bidi=1152921504606846976
schlecht initial_max_streams_bidi=1152921504606846977
gut initial_max_streams_uni=1152921504606846976
schlecht initial_max_streams_uni=1152921504606846977
echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
