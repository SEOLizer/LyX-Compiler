#!/usr/bin/env bash
# tests/quic_server_3891_test.sh -- #3891: std.net.quic als Server (QUICAccept)
# gegen aioquic: Handschlag, bidirektionaler und unidirektionale Streams,
# Verlust, Quellportwechsel des Clients (Migration), falsches ALPN,
# 3x-Grenze vor der Adresspruefung; dazu Lyx <-> Lyx.
# Braucht aioquic (requirements-ci.txt). QUIC_PY waehlt den Interpreter.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
PY="${QUIC_PY:-python3}"
TMP="$(mktemp -d)"; trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

if ! (ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$ROOT/tests/net/quic_srv_3891.lyx" -o "$TMP/p" >"$TMP/b.log" 2>&1); then
  no "uebersetzen" "$(grep -i error "$TMP/b.log" | head -3)"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi

( cd "$TMP" || exit 1
  ec() { openssl ecparam -genkey -name prime256v1 2>/dev/null | openssl pkcs8 -topk8 -nocrypt -out "$1"; }
  ec cakey.pem
  openssl req -x509 -key cakey.pem -out ca.pem -days 30 -subj /CN=quic-ca -addext keyUsage=critical,keyCertSign 2>/dev/null
  ec leafkey.pem
  openssl req -new -key leafkey.pem -subj /CN=localhost -out leaf.csr 2>/dev/null
  printf 'basicConstraints=CA:FALSE\nsubjectAltName=DNS:localhost\nextendedKeyUsage=serverAuth\n' > ext
  openssl x509 -req -in leaf.csr -CA ca.pem -CAkey cakey.pem -CAcreateserial -extfile ext -days 30 -out leaf.pem 2>/dev/null )
NOW=$(date +%s)
PORT=$((20000 + RANDOM % 20000))

server() { PORT=$((PORT+1)); ( ulimit -v 4000000; timeout 60 "$TMP/p" s "$PORT" "$TMP" "$NOW" ) >"$TMP/s" 2>&1 & SRV=$!
  for _ in $(seq 50); do grep -q bereit "$TMP/s" 2>/dev/null && break; sleep 0.1; done; sleep 0.2; }
hat() { grep -q -- "$2" "$1" && ok "$3" || no "$3" "$(grep -v verworfen "$1" | tail -6 | tr '\n' ' ')"; }

server
( ulimit -v 4000000; timeout 60 "$TMP/p" c "$PORT" "$TMP" "$NOW" ) >"$TMP/c" 2>&1; wait $SRV
hat "$TMP/c" "^echo_gleich=1" "Lyx-Client <-> Lyx-Server: 200000 Byte bitgleich zurueck"
hat "$TMP/s" "^echo=200000" "Lyx-Server: 200000 Byte gelesen"

if ! "$PY" -c "import aioquic" 2>/dev/null; then
  echo "SKIP: aioquic fehlt ($PY) -- die QUIC-Serverrolle ist NICHT gegen eine Fremdgegenstelle gemessen"
  echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]; exit
fi
client() { ( timeout 60 "$PY" "$ROOT/tests/net/quic_srv_3891_client.py" "$PORT" "$TMP/ca.pem" "$1" ) >"$TMP/c" 2>&1; }

for m in gut verlust umbinden; do
  server; client $m; wait $SRV
  hat "$TMP/c" "^echo 200000 1" "$m: aioquic liest 200000 Byte bitgleich zurueck"
  hat "$TMP/c" "^uni 3 1" "$m: unidirektionale Streams in beide Richtungen (2 und 3)"
  # Unter Verlust kann das eine CONNECTION_CLOSE selbst verloren gehen.
  [ $m != verlust ] && hat "$TMP/s" "^peer=0" "$m: Server sieht ein fehlerfreies CONNECTION_CLOSE"
  [ $m = verlust ] && hat "$TMP/c" "^verworfen" "verlust: der Proxy hat wirklich verworfen"
  [ $m = umbinden ] && hat "$TMP/c" "^umgebunden" "umbinden: der Quellport hat wirklich gewechselt"
done

# Portwechsel unter einem reinen ACK (~40 Byte): die 3x-Grenze des neuen Pfads
# darf die Pfadpruefung nicht aushungern.
server; client download; wait $SRV
hat "$TMP/s" "^srv_migrate=0" "QUICMigrate auf der Serververbindung wird abgelehnt"
hat "$TMP/c" "^umgebunden" "download: der Quellport hat mitten im Download gewechselt"
hat "$TMP/c" "^download 300000 1" "download: 300000 Byte bitgleich trotz Portwechsel unter einem ACK"

server; client alpn; wait $SRV
hat "$TMP/s" "^alert=120" "falsches ALPN: no_application_protocol"
hat "$TMP/c" "^abbruch" "falsches ALPN: aioquic bricht ab"

# Nur das erste ClientHello (1200 Byte) kommt an: hoechstens 3600 Byte zurueck.
server; client stumm; kill $SRV 2>/dev/null; wait $SRV 2>/dev/null
SB=$(awk '/^byte /{print $3}' "$TMP/c")
[ -n "$SB" ] && [ "$SB" -gt 0 ] && [ "$SB" -le 3600 ] && ok "3x-Grenze vor der Adresspruefung: $SB Byte" || no "3x-Grenze" "Server sendete '$SB' Byte"

echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
