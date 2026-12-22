#!/usr/bin/env bash
# tests/quic_retry_3826_test.sh -- #3826: Retry (RFC 9000 8.1.2, 17.2.5; RFC 9001
# 5.8) auf der Client-Seite, gegen aioquic.
#   * Server mit Retry: der Handschlag gelingt, 200000 Byte kommen bitgleich
#     zurueck, und der SERVER bestaetigt "retry 1" -- er hat den Token des
#     Clients gesehen und die retry_source_connection_id in seinen Parametern
#     (die der Client pruefen muss) gesetzt. Gegenprobe: ohne Retry meldet er
#     "retry 0"; sonst waere "retry 1" kein Beleg.
#   * Retry mit verfaelschtem Integritaetstag: der Client verwirft es (17.2.5.2)
#     und baut KEINE Verbindung auf -- ein Client, der den Tag nicht prueft,
#     wuerde dem Retry folgen und sich verbinden.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
PY="${QUIC_PY:-python3}"
if ! "$PY" -c "import aioquic" 2>/dev/null; then
  echo "SKIP: aioquic fehlt ($PY) -- Retry ist NICHT gemessen (pip install -r requirements-ci.txt)"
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
chk() { [ "$(w "$1")" = "$2" ] && ok "$3" || no "$3" "$1: erwartet $2, ist '$(w "$1")'"; }
srv() { grep -q -- "$1" "$TMP/srv.log" && ok "$2" || no "$2" "Server: $(head -5 "$TMP/srv.log")"; }

lauf any
chk connected 1 "ohne Retry: Handschlag"
srv "retry 0" "ohne Retry: Server meldet retry 0 (Gegenprobe)"

lauf retry
chk connected 1 "mit Retry: Handschlag"
srv "retry 1" "mit Retry: Server hat Token und retry_source_connection_id gesehen"
chk gross 1 "mit Retry: 200000 Byte bitgleich"
chk stream2 1 "mit Retry: zweiter Stream bitgleich"
srv "^ende 0x0" "mit Retry: Server sieht ein fehlerfreies CONNECTION_CLOSE"

lauf retrykaputt
srv "retry verfaelscht gesendet" "kaputter Tag: Retry wurde wirklich gesendet"
chk connected 0 "kaputter Tag: Retry verworfen, keine Verbindung"
chk rc -302 "kaputter Tag: Zeitueberschreitung statt Folgen"
echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
