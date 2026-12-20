#!/usr/bin/env bash
# tests/quic_3417_test.sh -- std.net.quic gegen aioquic (#3417): TLS-1.3-Handschlag
# in CRYPTO-Frames, Transportparameter, drei Cipher-Suiten, Streams mit
# Flusskontrolle, Schluesselerneuerung, Wiederholung bei Verlust, 0-RTT.
# Beide Seiten: falsches Vertrauen, falscher Name und falsche Transportparameter
# MUESSEN abbrechen, und der Server muss den Grund erfahren.
#
# Braucht aioquic (requirements-ci.txt). QUIC_PY waehlt den Interpreter.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
PY="${QUIC_PY:-python3}"
if ! "$PY" -c "import aioquic" 2>/dev/null; then
  echo "SKIP: aioquic fehlt ($PY) -- der QUIC-Handschlag ist NICHT gemessen (pip install -r requirements-ci.txt)"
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

# lauf <servermodus> <clientmodus> [ca|fremd]: Ergebnis in $OUT und $TMP/srv.log
lauf() {
  : > "$TMP/srv.log"
  "$PY" -u "$ROOT/tests/net/quic_3417_server.py" "$TMP" "$1" >"$TMP/srv.log" 2>&1 & SRV=$!
  local i port=""
  for i in $(seq 100); do port="$(sed -n 's/^PORT //p' "$TMP/srv.log")"; [ -n "$port" ] && break; sleep 0.1; done
  if [ -z "$port" ]; then no "Server $1" "$(tail -3 "$TMP/srv.log")"; OUT=""; kill $SRV 2>/dev/null; SRV=""; return; fi
  OUT="$( ulimit -v 4000000; timeout 60 "$TMP/q" "$port" "$TMP/${3:-ca}.der" "$2" 2>&1 )"
  local rc=$?
  [ "$rc" -lt 128 ] && [ "$rc" -ne 124 ] || no "Lauf $1/$2" "rc=$rc"
  # Der Server meldet ein Verbindungsende erst nach seiner Nachlaufzeit.
  for i in $(seq 40); do grep -q '^ende ' "$TMP/srv.log" && break; sleep 0.1; done
  kill $SRV 2>/dev/null; wait $SRV 2>/dev/null; SRV=""
}
w() { echo "$OUT" | sed -n "s/^$1=//p" | head -1; }
chk() { [ "$(w "$1")" = "$2" ] && ok "$3" || no "$3" "$1: erwartet $2, ist '$(w "$1")'"; }
srv() { grep -q -- "$1" "$TMP/srv.log" && ok "$2" || no "$2" "Server: $(head -5 "$TMP/srv.log")"; }

grundlauf() { # modus suite-dezimal suite-hex
  lauf "$1" x
  chk connected 1 "$1: Handschlag mit Kettenpruefung"
  chk suite "$2" "$1: Suite $3 ausgehandelt"
  srv "suite $3" "$1: Server nennt dieselbe Suite"
  srv "alpn hq-interop" "$1: ALPN angekommen"
  chk kurz 1 "$1: 300 Byte bitgleich zurueck"
  chk gross 1 "$1: 200000 Byte bitgleich zurueck (ueber beide Flussfenster)"
  chk fin -2 "$1: FIN der Gegenseite gelesen"
  chk stream2_id 4 "$1: zweiter Stream hat die ID 4"
  chk stream2 1 "$1: zweiter Stream bitgleich"
  srv "^ende 0x0" "$1: Server sieht ein fehlerfreies CONNECTION_CLOSE"
}
grundlauf aes128 4865 0x1301
grundlauf aes256 4866 0x1302
grundlauf chacha 4867 0x1303

for m in aes128 chacha; do
  lauf $m k
  chk ku_phase 1 "$m: eigene Schluesselerneuerung eingeleitet"
  chk nach_ku 1 "$m: Daten nach der eigenen Erneuerung"
  chk server_ku_echo 9 "$m: Ausloeser der Server-Erneuerung beantwortet"
  srv "keyupdate vom Server" "$m: Server hat erneuert"
  chk nach_server_ku 1 "$m: Daten nach der Server-Erneuerung"
  chk phase_nach_server_ku 0 "$m: Senderichtung ist der Server-Erneuerung gefolgt"
  chk gross 1 "$m: 200000 Byte nach zwei Erneuerungen"
done

lauf any r
chk sitzung 256 "0-RTT: Sitzungsticket empfangen und exportiert"
chk frueh 2 "0-RTT: angenommen (Client)"
srv "resumed 1 early 1" "0-RTT: angenommen (Server)"
chk frueh_echo 1 "0-RTT: fruehe Daten bitgleich zurueck"
chk nach_frueh 1 "0-RTT: Stream danach benutzbar"

lauf kein0rtt r
chk frueh 3 "0-RTT abgelehnt: erkannt"
chk frueh_echo 1 "0-RTT abgelehnt: Daten in 1-RTT erneut gesendet, bitgleich"
chk nach_frueh 1 "0-RTT abgelehnt: Stream danach benutzbar"

lauf verlust x
chk connected 1 "Verlust (jedes 5. Datagramm): Handschlag"
srv "^verworfen" "Verlust: der Stoerer hat wirklich verworfen"
chk gross 1 "Verlust: 200000 Byte bitgleich (Wiederholung)"
chk stream2 1 "Verlust: zweiter Stream bitgleich"

lauf korrupt x
chk connected 1 "Verfaelschung (jedes 5. Datagramm): Handschlag"
srv "^verfaelscht 0" "Verfaelschung: Richtung Server gestoert"
srv "^verfaelscht 1" "Verfaelschung: Richtung Client gestoert"
chk gross 1 "Verfaelschung: 200000 Byte bitgleich (verfaelschte Pakete verworfen)"
chk stream2 1 "Verfaelschung: zweiter Stream bitgleich"

lauf aes128 s
chk gross 1 "ohne AES-Hardware: AES-128 bitgleich"
lauf aes256 s
chk gross 1 "ohne AES-Hardware: AES-256 bitgleich"

lauf any x fremd
chk connected 0 "fremde Vertrauenswurzel: abgewiesen"
chk rc -303 "fremde Vertrauenswurzel: TLS-Fehler"
chk alert 42 "fremde Vertrauenswurzel: bad_certificate"
srv "^ende 0x12a" "fremde Vertrauenswurzel: CONNECTION_CLOSE 0x012a beim Server"

lauf any n
chk connected 0 "falscher Name: abgewiesen"
chk alert 42 "falscher Name: bad_certificate"

lauf falschid x
chk connected 0 "falsche original_destination_connection_id: abgewiesen"
chk rc -304 "falsche Transportparameter: Protokollfehler"
srv "^ende 0x8" "falsche Transportparameter: TRANSPORT_PARAMETER_ERROR beim Server"

echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
