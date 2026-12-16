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
cleanup() { for p in "$SRV" "$SHA" "$AI" "$S6" "$S512" "$QX"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done; rm -rf "$TMP"; }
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

# Varianten (#3370): SHA-256, auth-int und beides werden gegengerechnet (200);
# SHA-512-256 und qop=foo bleiben abgewiesen (-5, -6).
python3 -I "$ROOT/tests/net/sip_digest_server_3348.py" "$TMP/port_sha" "$TMP/sha.log" sha256 &
SHA=$!
python3 -I "$ROOT/tests/net/sip_digest_server_3348.py" "$TMP/port_ai" "$TMP/ai.log" authint &
AI=$!
python3 -I "$ROOT/tests/net/sip_digest_server_3348.py" "$TMP/port_s6" "$TMP/s6.log" sha256ai &
S6=$!
python3 -I "$ROOT/tests/net/sip_digest_server_3348.py" "$TMP/port_512" "$TMP/s512.log" sha512 &
S512=$!
python3 -I "$ROOT/tests/net/sip_digest_server_3348.py" "$TMP/port_qx" "$TMP/qx.log" qopx &
QX=$!
for _ in $(seq 1 100); do [ -s "$TMP/port_sha" ] && [ -s "$TMP/port_ai" ] && [ -s "$TMP/port_s6" ] && [ -s "$TMP/port_512" ] && [ -s "$TMP/port_qx" ] && break; sleep 0.05; done
psha="$(cat "$TMP/port_sha")"; pai="$(cat "$TMP/port_ai")"

out="$(ulimit -v 4000000; SIP_TEST_PORT="$port" SIP_TEST_PORT_SHA="$psha" SIP_TEST_PORT_AUTHINT="$pai" SIP_TEST_PORT_SHA256AI="$(cat "$TMP/port_s6")" SIP_TEST_PORT_SHA512="$(cat "$TMP/port_512")" SIP_TEST_PORT_QOPX="$(cat "$TMP/port_qx")" timeout 60 "$TMP/sip" 2>&1)"
rc=$?
[ "$rc" -ge 128 ] && no "Lauf" "rc=$rc (Signal)"
wait "$SRV" "$SHA" "$AI" "$S6" "$S512" "$QX" 2>/dev/null; SRV=""

grep -q "^md5 abc: OK$"              <<<"$out" && ok "MD5 abc = RFC 1321" || no "MD5 abc" "$out"
grep -q "^md5 leer: OK$"             <<<"$out" && ok "MD5 leer = RFC 1321" || no "MD5 leer" "$out"
grep -q "^digest RFC2617: OK$"       <<<"$out" && ok "Digest = RFC 2617 §3.5" || no "Digest RFC 2617" "$out"
grep -q "^digest nc wirkt: OK$"      <<<"$out" && ok "Gegenprobe: nc aendert die Antwort" || no "nc" "$out"
grep -q "^digest passwort wirkt: OK$" <<<"$out" && ok "Gegenprobe: Passwort aendert die Antwort" || no "Passwort" "$out"
grep -q "^SHA-256 REGISTER 200: OK$"  <<<"$out" && ok "SHA-256 (RFC 7616): Server rechnet nach, 200" || no "SHA-256" "$out"
grep -q "^auth-int REGISTER 200: OK$" <<<"$out" && ok "qop=auth-int: Server rechnet nach, 200" || no "auth-int" "$out"
grep -q "^SHA-256 mit auth-int REGISTER 200: OK$" <<<"$out" && ok "SHA-256 + auth-int: Server rechnet nach, 200" || no "SHA-256 auth-int" "$out"
grep -q "^SHA-256 Antwort 64 Zeichen: OK$" <<<"$out" && ok "SHA-256-Antwort hat 64 Hexzeichen" || no "64 Zeichen" "$out"
grep -q "^auth-int aendert die Antwort: OK$" <<<"$out" && ok "Gegenprobe: auth-int aendert die Antwort" || no "auth-int wirkt" "$out"
grep -q "^algorithmus SHA-512-256 abgewiesen: OK$" <<<"$out" && ok "anderer Algorithmus: laut abgewiesen (-5)" || no "SHA-512-256" "$out"
grep -q "^qop foo abgewiesen: OK$"    <<<"$out" && ok "qop ohne auth/auth-int: laut abgewiesen (-6)" || no "qop foo" "$out"
grep -q "^register-code: 200$"       <<<"$out" && ok "REGISTER mit Digest -> 200" || no "REGISTER 200" "$out"
grep -q "^message-code: 200$"        <<<"$out" && ok "MESSAGE -> 200" || no "MESSAGE" "$out"
grep -q "^register-falsch-code: 403$" <<<"$out" && ok "falsches Passwort -> 403 (Gegenseite)" || no "falsches Passwort" "$out"

# Der Server-Log belegt die Wirkung auf dem Draht.
grep -qx "REG-challenge" "$TMP/srv.log" && ok "Server: erste Anfrage ohne Authorization" || no "Challenge" "$(cat "$TMP/srv.log")"
grep -qx "REG-ok" "$TMP/srv.log"        && ok "Server: Digest mit richtigem Passwort angenommen" || no "REG-ok" "$(cat "$TMP/srv.log")"
grep -qx "REG-bad" "$TMP/srv.log"       && ok "Server: Digest mit falschem Passwort abgewiesen" || no "REG-bad" "$(cat "$TMP/srv.log")"
# Zufall: jede REGISTER-Transaktion hat einen eigenen branch, und zwei Digest-Antworten
# haben verschiedene cnonce (RFC 3261 17.1.3, RFC 2617 3.2.2).
[ "$(grep -c '^REG-branch' "$TMP/srv.log")" -eq 4 ] && [ -z "$(grep '^REG-branch' "$TMP/srv.log" | sort | uniq -d)" ] \
  && ok "Via-branch: vier REGISTER, alle verschieden" || no "Via-branch gleich" "$(grep '^REG-branch' "$TMP/srv.log")"
[ -n "$(grep '^REG-cnonce' "$TMP/srv.log")" ] && [ -z "$(grep '^REG-cnonce' "$TMP/srv.log" | sort | uniq -d)" ] \
  && ok "cnonce: zwei Digest-Antworten mit verschiedener cnonce" || no "cnonce gleich" "$(grep '^REG-cnonce' "$TMP/srv.log")"
grep -qx "MSG from=bob" "$TMP/srv.log"  && ok "MESSAGE: Absender bob im From" || no "Absender" "$(cat "$TMP/srv.log")"
grep -q "TIMEOUT" "$TMP/srv.log" && no "Server-Frist" "Anfragen fehlen"
grep -qx "REG-ok" "$TMP/sha.log" && grep -qx "REG-ok" "$TMP/ai.log" && grep -qx "REG-ok" "$TMP/s6.log" || no "Varianten-Server (REG-ok fehlt)" "$(cat "$TMP/sha.log" "$TMP/ai.log" "$TMP/s6.log" 2>/dev/null)"
grep -q "REG-alg SHA-256 qop auth-int" "$TMP/s6.log" && ok "Draht: algorithm=SHA-256 und qop=auth-int stehen im Authorization" || no "Draht" "$(cat "$TMP/s6.log")"
grep -q "REG-alg" "$TMP/s512.log" "$TMP/qx.log" && no "abgewiesene Challenge wurde beantwortet" "$(cat "$TMP/s512.log" "$TMP/qx.log")" || ok "abgewiesene Challenges: keine zweite Anfrage gesendet"

echo "=== $PASS PASS, $FAIL FAIL ==="
[ "$FAIL" -eq 0 ]
