#!/usr/bin/env bash
# tests/quic_transport_4025_test.sh -- #4025: std.net.quic, die nachgezogenen
# Transportfunktionen. Lyx <-> Lyx laeuft immer; die Faelle gegen aioquic
# (requirements-ci.txt, QUIC_PY waehlt den Interpreter) melden SKIP, wenn es fehlt.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
PY="${QUIC_PY:-python3}"
TMP="$(mktemp -d)"; trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

if ! (ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$ROOT/tests/net/quic_4025.lyx" -o "$TMP/p" >"$TMP/b.log" 2>&1); then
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

server() { PORT=$((PORT+1)); : >"$TMP/s"; ( ulimit -v 4000000; timeout 60 "$TMP/p" s "$PORT" "$TMP" "$NOW" "$1" ) >"$TMP/s" 2>&1 & SRV=$!
  for _ in $(seq 50); do grep -q bereit "$TMP/s" 2>/dev/null && break; sleep 0.1; done; sleep 0.2; }
lyxclient() { ( ulimit -v 4000000; timeout 60 "$TMP/p" c "${2:-$PORT}" "$TMP" "$NOW" "$1" ) >"$TMP/c" 2>&1; }
peer() { timeout 60 "$PY" -u "$ROOT/tests/net/quic_4025_peer.py" "$TMP" "$PORT" "$1" >"$TMP/c" 2>&1; }
# proxy <modus>: Zwischenstation vor den laufenden Server; VPORT ist ihr Port.
proxy() { : >"$TMP/x"; python3 -u "$ROOT/tests/net/quic_4025_proxy.py" "$PORT" "$1" >"$TMP/x" 2>&1 & PX=$!
  VPORT=""; for _ in $(seq 50); do VPORT="$(sed -n 's/^PORT //p' "$TMP/x")"; [ -n "$VPORT" ] && break; sleep 0.1; done; }
hat() { grep -q -- "$2" "$1" && ok "$3" || no "$3" "$(grep -v verworfen "$1" | tail -8 | tr '\n' ' ')"; }
nz() { grep -c -- "$2" "$1"; }

AIO=1
"$PY" -c "import aioquic" 2>/dev/null || { AIO=0; echo "SKIP: aioquic fehlt ($PY) -- die Fremdgegenstelle ist NICHT gemessen"; }

# ── Mehrere Verbindungen je Server-Socket ──
if [ $AIO = 1 ]; then
  server mehrfach; peer mehrfach; wait $SRV
  hat "$TMP/s" "^angenommen=3" "mehrfach: drei Verbindungen an einem Socket"
  [ "$(nz "$TMP/c" '^echo . 1')" = 3 ] && ok "mehrfach: drei Echos zu je 100000 Byte bitgleich" || no "mehrfach: Echos" "$(tail -8 "$TMP/c" | tr '\n' ' ')"
  hat "$TMP/s" "^echo1=100000" "mehrfach: auch die zuletzt bediente Verbindung vollstaendig"
  hat "$TMP/s" "^peer=0" "mehrfach: drei fehlerfreie CONNECTION_CLOSE"
fi

# ── Eigene Verbindungs-IDs (NEW_CONNECTION_ID / RETIRE_CONNECTION_ID) ──
server wandern; lyxclient wandern; wait $SRV
hat "$TMP/c" "^mig1=1" "CIDs: Lyx-Client wandert am Lyx-Server"
hat "$TMP/c" "^mig2=1" "CIDs: zweiter Wechsel (ID nachgeliefert)"
hat "$TMP/c" "^echo2=1" "CIDs: 100000 Byte bitgleich danach"
hat "$TMP/s" "^echos=3" "CIDs: Server hat alle drei Stroeme bedient"
if [ $AIO = 1 ]; then
  server cids; peer cids; wait $SRV
  hat "$TMP/c" "^vorrat 3$" "CIDs: aioquic bekommt drei Ersatz-IDs"
  hat "$TMP/c" "^verschieden 9" "CIDs: acht Wechsel auf immer neue IDs"
  hat "$TMP/c" "^vorrat_danach 3$" "CIDs: zurueckgegebene IDs werden ersetzt"
  hat "$TMP/c" "^echo_danach 1" "CIDs: Verbindung laeuft danach bitgleich"
fi

# ── MAX_STREAMS ──
server stroeme; lyxclient stroeme; wait $SRV
hat "$TMP/c" "^stroeme_gut=100" "MAX_STREAMS: 100 bidirektionale Streams nacheinander bitgleich (Grenze 4)"
hat "$TMP/c" "^uni_gut=30" "MAX_STREAMS: 30 unidirektionale Streams (Grenze 4)"
hat "$TMP/s" "^uni=30" "MAX_STREAMS: Server hat alle 30 gelesen"
hat "$TMP/c" "^rc_ende=-1" "MAX_STREAMS: keine Verletzung gemeldet"
if [ $AIO = 1 ]; then
  server stroeme; peer stroeme; wait $SRV
  hat "$TMP/c" "^stroeme_gut 40" "MAX_STREAMS: aioquic oeffnet 40 Streams, je vier gleichzeitig"
  server stroeme; peer abbruch; wait $SRV
  hat "$TMP/c" "^resets 12" "STOP_SENDING: jeder mit RESET_STREAM beantwortet, Platz frei"
  hat "$TMP/c" "^echo_danach 1" "STOP_SENDING: Verbindung laeuft danach"
fi

server stroeme; proxy verlust; lyxclient stroeme "$VPORT"; wait $SRV; kill $PX 2>/dev/null
hat "$TMP/x" "^verworfen" "Verlust: die Zwischenstation hat wirklich verworfen"
hat "$TMP/c" "^stroeme_gut=100" "Verlust: MAX_STREAMS wird wiederholt, 100 Streams bitgleich"
hat "$TMP/c" "^uni_gut=30" "Verlust: 30 unidirektionale Streams"

# ── Pfadpruefung (RFC 9000 8.2, 9) ──
# Nur pruefende Rahmen vom neuen Port: genau EINE Antwort dorthin (PATH_RESPONSE,
# aufgefuellt), kein Wechsel -- ein wechselnder Server schickt zusaetzlich seine
# eigene PATH_CHALLENGE. Nach der aktiven Migration sendet er an eine neue ID.
server wandern; proxy probe; lyxclient wandern "$VPORT"; kill $SRV $PX 2>/dev/null; wait $SRV 2>/dev/null
P1="$(grep '^srv 1 .* gesperrt' "$TMP/x" | awk '{print $3}' | tr '\n' ' ')"
[ "$(echo $P1 | wc -w)" = 1 ] && [ "${P1%% *}" -ge 1200 ] && ok "Probe: genau eine aufgefuellte Antwort auf dem neuen Pfad" || no "Probe: Antworten auf dem neuen Pfad" "'$P1' $(grep -c . "$TMP/x")"
hat "$TMP/c" "^mig1=1" "Probe: die Migration gelingt trotzdem"
hat "$TMP/c" "^echo2=1" "Probe: Daten danach bitgleich"
ID0="$(grep '^srv 0 ' "$TMP/x" | awk '{print $4}' | tail -1)"
ID1="$(grep '^srv 1 ' "$TMP/x" | awk '{print $4}' | tail -1)"
[ -n "$ID1" ] && [ "$ID0" != "$ID1" ] && ok "Migration: der Server wechselt selbst die Verbindungs-ID" || no "Migration: Server-DCID" "$ID0 $ID1"
# NAT-Umbindung unter einem winzigen Paket: die erste Pruefung passt nur
# unaufgefuellt in die 3x-Grenze, also folgt eine zweite mit 1200 Byte.
server klein; proxy rebind; lyxclient klein "$VPORT"; wait $SRV; kill $PX 2>/dev/null
hat "$TMP/x" "^umgebunden [0-9][0-9]$" "MTU: Umbindung unter einem Paket unter 100 Byte"
K="$(grep '^srv 1 ' "$TMP/x" | awk '{print $3}' | head -1)"
[ -n "$K" ] && [ "$K" -lt 400 ] && ok "MTU: erste Pruefung unaufgefuellt ($K Byte)" || no "MTU: erste Pruefung" "'$K'"
grep '^srv 1 ' "$TMP/x" | awk '$3>=1200{f=1} END{exit !f}' && ok "MTU: zweite Pruefung mit 1200 Byte" || no "MTU: keine 1200-Byte-Pruefung" "$(grep '^srv 1' "$TMP/x" | head | tr '\n' ' ')"
hat "$TMP/c" "^gut=2" "MTU: Daten auf dem neuen Pfad"
hat "$TMP/s" "^rc_ende=0\|^peer=0" "MTU: Verbindung fehlerfrei beendet"

# ── Versionen (RFC 9000 6, 9368, 9369) ──
V1=1; V2=1798521807
if (ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$ROOT/tests/net/quic_4025_vek.lyx" -o "$TMP/vek" >"$TMP/b.log" 2>&1); then
  ( ulimit -v 4000000; "$TMP/vek" ) >"$TMP/c" 2>&1
  [ "$(grep -c '=1$' "$TMP/c")" = 10 ] && ok "Festwerte: RFC 9369 A (v2 Initial), Retry-Tag v1 und v2" || no "Festwerte" "$(tr '\n' ' ' <"$TMP/c")"
else no "uebersetzen vek" "$(grep -i error "$TMP/b.log" | head -3)"; fi
vfall() { # servermodus clientmodus erwartete-version name
  server $1; lyxclient $2; wait $SRV
  hat "$TMP/c" "^version=$3\$" "$4: Client in Version $3"
  hat "$TMP/s" "^version=$3\$" "$4: Server in Version $3"
  hat "$TMP/c" "^echo=1" "$4: 100000 Byte bitgleich"
  hat "$TMP/c" "^ku=1" "$4: Schluesselerneuerung"
}
vfall vsrv0 v11 $V1 "v1"
vfall vsrv0 v22 $V2 "v2 von Anfang an"
vfall vsrv2 v12 $V2 "kompatibler Wechsel v1 nach v2"
vfall vsrv0 v12 $V1 "Server ohne Vorliebe bleibt bei v1"
vfall vsrv0 vn $V1 "Version Negotiation (Lyx <-> Lyx)"
server vsrv0; proxy vnfalsch; lyxclient v11 "$VPORT"; kill $SRV $PX 2>/dev/null; wait $SRV 2>/dev/null
hat "$TMP/x" "^vn gefaelscht" "Herabstufung: gefaelschte VN gesendet"
hat "$TMP/c" "^rc=-304" "Herabstufung: Client bricht mit Protokollfehler ab"
if [ $AIO = 1 ]; then
  server vsrv2; peer v1; wait $SRV
  hat "$TMP/c" "^version $V2" "aioquic-Client: kompatibler Wechsel nach v2"
  hat "$TMP/c" "^echo 1" "aioquic-Client v2: bitgleich"
  hat "$TMP/c" "^zweites 1" "aioquic-Client v2: zweiter Strom"
  server vsrv0; peer v2; wait $SRV
  hat "$TMP/s" "^version=$V2" "aioquic-Client nur v2: Server antwortet in v2"
  hat "$TMP/c" "^zweites 1" "aioquic-Client nur v2: bitgleich"
  server vsrv0; peer vnroh; kill $SRV 2>/dev/null; wait $SRV 2>/dev/null
  hat "$TMP/c" "^vn 1 0 True True" "VN: Kopf, beide IDs vertauscht"
  hat "$TMP/c" "^liste \['0x1', '0x6b3343cf', '0x1a2a3a4a'\]" "VN: Versionsliste"
  hat "$TMP/c" "^klein verworfen" "VN: kleines Datagramm unbeantwortet"
  for m in "v11 $V1" "v12 $V2" "v22 $V2" "vn $V1"; do
    set -- $m; PORT=$((PORT+1)); : >"$TMP/s"
    timeout 40 "$PY" -u "$ROOT/tests/net/quic_4025_peer.py" "$TMP" "$PORT" server >"$TMP/s" 2>&1 & SRV=$!
    for _ in $(seq 100); do grep -q bereit "$TMP/s" && break; sleep 0.1; done
    lyxclient $1; kill $SRV 2>/dev/null; wait $SRV 2>/dev/null
    hat "$TMP/c" "^version=$2\$" "Lyx-Client $1 gegen aioquic-Server: Version $2"
    hat "$TMP/c" "^echo=1" "Lyx-Client $1 gegen aioquic-Server: bitgleich"
    hat "$TMP/c" "^ecn=0" "ECN: aioquic bestaetigt ohne Zaehler -- Lyx-Client $1 gibt ECN auf"
  done
fi

# ── Retry als Server (RFC 9000 8.1.2) ──
# Ein Retry hat die Typbits 11 (Version 1): erstes Byte f0..ff.
server retry; proxy mitschnitt; lyxclient einmal "$VPORT"; wait $SRV; kill $PX 2>/dev/null
hat "$TMP/x" "^lang 0 [0-9]* f" "Retry: der Server antwortet mit Retry"
hat "$TMP/c" "^echo=1" "Retry: Lyx-Client folgt und prueft beide Verbindungs-IDs, 100000 Byte bitgleich"
hat "$TMP/s" "^echo=1" "Retry: Server nimmt den Token an"
server retry; proxy adresse; lyxclient einmal "$VPORT"; kill $SRV $PX 2>/dev/null; wait $SRV 2>/dev/null
hat "$TMP/c" "^peer=11" "Retry: Token von anderer Adresse -- INVALID_TOKEN"
if grep -q '^angenommen=1' "$TMP/s"; then no "Retry: fremder Token angenommen"; else ok "Retry: fremder Token legt keine Verbindung an"; fi
if [ $AIO = 1 ]; then
  server retry; proxy mitschnitt; PORT_ALT=$PORT; PORT=$VPORT; peer cids_einmal; PORT=$PORT_ALT; wait $SRV; kill $PX 2>/dev/null
  hat "$TMP/x" "^lang 0 [0-9]* f" "Retry: aioquic bekommt ein Retry"
  hat "$TMP/c" "^echo 1" "Retry: aioquic folgt, 100000 Byte bitgleich"
fi
server retry
{ printf 'retry mit openssl\n'; sleep 3; } | timeout 20 openssl s_client -quic -alpn hq-interop -connect 127.0.0.1:$PORT -CAfile "$TMP/ca.pem" -verify_return_error -quiet >"$TMP/c" 2>&1
kill $SRV 2>/dev/null; wait $SRV 2>/dev/null
hat "$TMP/s" "^angenommen=1" "Retry: openssl s_client -quic kommt durch"

# ── 0-RTT als Server (RFC 9001 4.6) ──
fruehfall() { # servermodus name
  server $1; lyxclient frueh; wait $SRV
  hat "$TMP/c" "^sitzung=256" "$2: Sitzung exportiert"
  hat "$TMP/c" "^zustand2=2" "$2: 0-RTT angenommen (Client)"
  hat "$TMP/s" "^verbindung2 frueh=1 byte=5000" "$2: 5000 Byte kamen als fruehe Daten an"
  hat "$TMP/c" "^echo2=1" "$2: bitgleich"
  hat "$TMP/c" "^zustand3=3" "$2: wiederholtes Ticket abgelehnt"
  hat "$TMP/s" "^verbindung3 frueh=0 byte=5000" "$2: Wiederholung kommt NICHT als fruehe Daten an"
  hat "$TMP/c" "^echo3=1" "$2: Daten in 1-RTT nachgesendet"
}
fruehfall frueh "0-RTT"
fruehfall fruehretry "0-RTT mit Retry"
hat "$TMP/s" "^verbindung1 frueh=0 byte=5000" "0-RTT: erste Verbindung ohne fruehe Daten"
if [ $AIO = 1 ]; then
  server frueh; peer frueh; wait $SRV
  hat "$TMP/c" "^tickets [1-9][0-9]* 4294967295" "0-RTT aioquic: Ticket mit max_early_data 0xffffffff"
  hat "$TMP/c" "^angenommen2 1" "0-RTT aioquic: angenommen"
  hat "$TMP/s" "^verbindung2 frueh=1 byte=5000" "0-RTT aioquic: als fruehe Daten angekommen"
  hat "$TMP/c" "^echo2 1" "0-RTT aioquic: bitgleich"
  hat "$TMP/c" "^angenommen3 0" "0-RTT aioquic: wiederholtes Ticket abgelehnt"
  hat "$TMP/s" "^verbindung3 frueh=0 byte=5000" "0-RTT aioquic: Wiederholung nicht als fruehe Daten"
fi

if [ $AIO = 1 ]; then
  server frueh; peer fruehv2; wait $SRV
  hat "$TMP/c" "^wieder2 0" "Tickets: aus Version 1 nicht in Version 2 angenommen (voller Handschlag)"
  hat "$TMP/c" "^echo2 1" "Tickets: die v2-Verbindung laeuft trotzdem"
  hat "$TMP/c" "^wieder3 1" "Tickets: in Version 1 angenommen (Gegenprobe)"
fi

# ── ECN (RFC 9000 13.4) ──
ecnfall() { server ecn; proxy $1; lyxclient ecn "$VPORT"; wait $SRV; kill $PX 2>/dev/null
  hat "$TMP/s" "^byte=800000" "ECN $1: 800000 Byte angekommen"; }
wert() { sed -n "s/^$2=//p" "$1" | head -1; }
ecnfall ecnmit
hat "$TMP/c" "^ecn=2" "ECN: Client hat den Pfad belegt"
hat "$TMP/s" "^ecn=2" "ECN: Server hat den Pfad belegt"
hat "$TMP/c" "^ce=0" "ECN: ohne Stau keine CE-Meldung"
hat "$TMP/x" "^marken 0 ohne 0 ect0 [1-9]" "ECN: jedes Paket des Clients traegt ECT(0)"
hat "$TMP/x" "^marken 1 ohne 0 ect0 [1-9]" "ECN: jedes Paket des Servers traegt ECT(0)"
F1=$(wert "$TMP/c" fenster)
ecnfall ce
hat "$TMP/c" "^ecn=2" "CE: ECN bleibt belegt"
[ "$(wert "$TMP/c" ce)" -ge 10 ] 2>/dev/null && ok "CE: Marken kommen ueber ACK_ECN zurueck ($(wert "$TMP/c" ce))" || no "CE: Marken" "$(wert "$TMP/c" ce)"
F2=$(wert "$TMP/c" fenster)
[ -n "$F1" ] && [ -n "$F2" ] && [ "$F2" -lt $((F1 / 2)) ] && ok "CE bremst: Fenster $F2 statt $F1" || no "CE bremst nicht" "Fenster $F2 statt $F1"
ecnfall ecnweg
hat "$TMP/c" "^ecn=0" "ECN geloescht: Client gibt ECN auf"
hat "$TMP/x" "^marken 0 ohne [1-9][0-9]* ect0" "ECN geloescht: Client sendet danach unmarkiert"
if [ $AIO = 1 ]; then
  server ecn; : >"$TMP/c"; lyxclient ecn; wait $SRV
  server stroeme; proxy ecnmit; PORT_ALT=$PORT; PORT=$VPORT; peer stroeme; PORT=$PORT_ALT; wait $SRV; kill $PX 2>/dev/null
  hat "$TMP/c" "^stroeme_gut 40" "ECN: Gegenstelle ohne ECN-Zaehler (aioquic) -- Verbindung laeuft"
fi

# ── Pacing (RFC 9002 7.7) ──
# Umlauf 100 ms: ohne Takt geht ein ganzes Fenster in einem Schub hinaus.
server ecn; proxy takt; lyxclient ecn "$VPORT"; wait $SRV; kill $PX 2>/dev/null
hat "$TMP/s" "^byte=800000" "Pacing: 800000 Byte angekommen"
SCHUB=$(grep '^schub ' "$TMP/x" | tail -1 | awk '{print $2}')
[ -n "$SCHUB" ] && [ "$SCHUB" -le 24 ] && ok "Pacing: hoechstens $SCHUB volle Datagramme in 5 ms" || no "Pacing: Schub" "'$SCHUB' Datagramme in 5 ms"
[ "$(wert "$TMP/c" fenster)" -gt 40000 ] 2>/dev/null && ok "Pacing: das Fenster waechst weiter ($(wert "$TMP/c" fenster))" || no "Pacing: Fenster" "$(wert "$TMP/c" fenster)"

echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
