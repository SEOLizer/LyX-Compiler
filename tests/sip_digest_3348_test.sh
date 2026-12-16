#!/usr/bin/env bash
# tests/sip_digest_3348_test.sh — std.net.sip: Digest (RFC 2617, MD5) und Absender (#3348).
#
# Vorher: SIPRegister las das Passwort nicht und reichte eine 401 nur als
# Statuscode weiter; SIPSendMessage fixierte den Absender auf "user".
# Gemessen wird in beiden Richtungen:
#   - MD5 gegen RFC 1321, Digest gegen den RFC-2617-Referenzvektor (§3.5);
#     eine andere nc und ein anderes Passwort AENDERN die Antwort.
#   - Gegen einen Mock-Server (Python/hashlib, unabhaengig von Lyx): die
#     zweite REGISTER-Anfrage mit richtigem Passwort wird mit 200 beantwortet,
#     mit falschem Passwort mit 403; der Absender "bob" erscheint im From.
# Der Port des Servers ist ein Ephemerport (bind 0), kein fester Port.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"
SRV=""
cleanup() { [ -n "$SRV" ] && kill "$SRV" 2>/dev/null; rm -rf "$TMP"; }
trap cleanup EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

SRC="$ROOT/tests/net/sip_3348.lyx"
if ! (ulimit -v 4000000; "$LYXC" "$SRC" --std-path="$ROOT" -o "$TMP/sip" >"$TMP/compile.log" 2>&1); then
  no "Uebersetzung" "$(tail -3 "$TMP/compile.log")"
  echo "=== $PASS PASS, $FAIL FAIL ==="; exit 1
fi

python3 -I "$ROOT/tests/net/sip_digest_server_3348.py" "$TMP/port" "$TMP/srv.log" &
SRV=$!
for _ in $(seq 1 100); do [ -s "$TMP/port" ] && break; sleep 0.05; done
port="$(cat "$TMP/port" 2>/dev/null)"
if [ -z "$port" ]; then no "Mock-Server" "kein Port"; echo "=== $PASS PASS, $FAIL FAIL ==="; exit 1; fi

out="$(SIP_TEST_PORT="$port" ulimit -v 4000000; SIP_TEST_PORT="$port" timeout 60 "$TMP/sip" 2>&1)"
rc=$?
[ "$rc" -ge 128 ] && no "Lauf" "rc=$rc (Signal)"
wait "$SRV" 2>/dev/null; SRV=""

grep -q "^md5 abc: OK$"              <<<"$out" && ok "MD5 abc = RFC 1321" || no "MD5 abc" "$out"
grep -q "^md5 leer: OK$"             <<<"$out" && ok "MD5 leer = RFC 1321" || no "MD5 leer" "$out"
grep -q "^digest RFC2617: OK$"       <<<"$out" && ok "Digest = RFC 2617 §3.5" || no "Digest RFC 2617" "$out"
grep -q "^digest nc wirkt: OK$"      <<<"$out" && ok "Gegenprobe: nc aendert die Antwort" || no "nc" "$out"
grep -q "^digest passwort wirkt: OK$" <<<"$out" && ok "Gegenprobe: Passwort aendert die Antwort" || no "Passwort" "$out"
grep -q "^register-code: 200$"       <<<"$out" && ok "REGISTER mit Digest -> 200" || no "REGISTER 200" "$out"
grep -q "^message-code: 200$"        <<<"$out" && ok "MESSAGE -> 200" || no "MESSAGE" "$out"
grep -q "^register-falsch-code: 403$" <<<"$out" && ok "falsches Passwort -> 403 (Gegenseite)" || no "falsches Passwort" "$out"

# Der Server-Log belegt die Wirkung auf dem Draht.
grep -qx "REG-challenge" "$TMP/srv.log" && ok "Server: erste Anfrage ohne Authorization" || no "Challenge" "$(cat "$TMP/srv.log")"
grep -qx "REG-ok" "$TMP/srv.log"        && ok "Server: Digest mit richtigem Passwort angenommen" || no "REG-ok" "$(cat "$TMP/srv.log")"
grep -qx "REG-bad" "$TMP/srv.log"       && ok "Server: Digest mit falschem Passwort abgewiesen" || no "REG-bad" "$(cat "$TMP/srv.log")"
grep -qx "MSG from=bob" "$TMP/srv.log"  && ok "MESSAGE: Absender bob im From" || no "Absender" "$(cat "$TMP/srv.log")"
grep -q "TIMEOUT" "$TMP/srv.log" && no "Server-Frist" "Anfragen fehlen"

echo "=== $PASS PASS, $FAIL FAIL ==="
[ "$FAIL" -eq 0 ]
