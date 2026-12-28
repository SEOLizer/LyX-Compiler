#!/usr/bin/env bash
# #4137: std.net.tls verlor empfangene Byte -- TlsFuetter nahm nur an, was in
# den Eingangspuffer passte, und pumpe schob mehr Klartext in den 24-KB-
# Anwendungspuffer, als er fasst (-5/-10). Lokaler openssl-Server, grosse
# Antwort, viele Records je read; verglichen wird Byte fuer Byte.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"

command -v openssl >/dev/null 2>&1 || { echo "SKIP openssl nicht im Pfad"; exit 0; }
TMP="$(mktemp -d)"; trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$TMP"' EXIT

openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 30 \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -subj /CN=localhost \
  -addext subjectAltName=DNS:localhost >/dev/null 2>&1 || { echo "FAIL Zertifikat"; exit 1; }
openssl x509 -in "$TMP/cert.pem" -outform DER -out "$TMP/cert.der"
seq 1 80000 > "$TMP/daten.txt"      # 468894 Byte, jede Stelle unterscheidbar
GROESSE=$(stat -c %s "$TMP/daten.txt")

cat > "$TMP/holen.lyx" <<'EOF'
unit main;
import std.io;
import std.fs;
import std.alloc;
import std.net.socket;
import std.net.dns;
import std.net.tls;
import std.net.types;
import std.time;

fn main(): int64 {
  var der: int64 := alloc(8192);
  var n: int64 := ReadFile(GetArg(2) as pchar, der as pchar, 8192);
  if (n <= 0) { return 101; }
  var trust: int64 := alloc(16);
  poke64(trust, der);
  poke64(trust + 8, n);
  var tcp: TCPConn := TCPConnect(GetHostByName("127.0.0.1"), StrToInt(GetArg(1) as pchar));
  var ctx: TLSContext := TLSInitMitStore(trust, 1);
  var c: TLSConn := TLSConnect(ctx, tcp.fd, "localhost");
  if (c.connected == 0) { return 0 - c.rc; }
  var req: pchar := "GET /daten.txt HTTP/1.0\r\n\r\n";
  TLSWrite(c, req as int64, StrLen(req));
  // Der Server soll den Socket fuellen: viele Records je read.
  Sleep(500);
  var bufsize: int64 := StrToInt(GetArg(3) as pchar);
  var buf: int64 := alloc(32768);
  var r: int64 := 1;
  while (r > 0) {
    r := TLSRead(c, buf, bufsize);
    if (r > 0) { write(1, buf, r); }
  }
  if (r == -14) { return 0; }
  return 0 - r;
}
EOF
( cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/holen.lyx" -o "$TMP/holen" ) > "$TMP/bau.log" 2>&1 \
  || { echo "FAIL Uebersetzung"; tail -20 "$TMP/bau.log"; exit 1; }

FEHL=0
# Version, groesste Record-Groesse des Servers, Puffer des Aufrufers
for fall in "tls1_3 16384 16384" "tls1_3 4000 16384" "tls1_3 4000 100" \
            "tls1_2 16384 16384" "tls1_2 4000 16384" "tls1_2 4000 100"; do
  set -- $fall
  port=""
  for _ in 1 2 3 4 5; do
    p=$((20000 + RANDOM % 30000))
    ( cd "$TMP" && exec openssl s_server -quiet -accept "127.0.0.1:$p" -cert cert.pem -key key.pem \
        -WWW -"$1" -max_send_frag "$2" ) > "$TMP/srv.log" 2>&1 &
    srv=$!
    for _ in $(seq 1 100); do
      ss -ltn 2>/dev/null | grep "127.0.0.1:$p " >/dev/null && break
      sleep 0.1
    done
    kill -0 "$srv" 2>/dev/null && { port=$p; break; }
  done
  [ -n "$port" ] || { echo "SKIP kein freier Port"; exit 0; }
  ( ulimit -v 4000000; timeout 60 "$TMP/holen" "$port" "$TMP/cert.der" "$3" ) > "$TMP/antwort"
  rc=$?
  kill "$srv" 2>/dev/null; wait "$srv" 2>/dev/null
  if [ "$rc" -eq 0 ] && tail -c "$GROESSE" "$TMP/antwort" | cmp -s - "$TMP/daten.txt"; then
    echo "PASS $1 record=$2 puffer=$3: $GROESSE Byte vollstaendig"
  else
    echo "FAIL $1 record=$2 puffer=$3: rc=$rc, $(stat -c %s "$TMP/antwort") von $GROESSE Byte (+Kopf)"
    FEHL=1
  fi
done
# Handschlagstelle (TLSConnect): kein echter Server erzeugt einen 1.2-Flug ueber
# dem 20-KB-Eingangspuffer. Ein Zwischenstueck stellt darum nach dem
# ServerHello 6000 leere Handschlag-Records (30000 Byte, fuer das Transkript
# unsichtbar) vor den Rest des Flugs und schickt alles in einem Stueck.
if command -v python3 >/dev/null 2>&1; then
  cat > "$TMP/relay.py" <<'PYEOF'
import socket, sys, threading, time
l = socket.socket(); l.bind(("127.0.0.1", 0)); l.listen(1)
print(l.getsockname()[1], flush=True)
c, _ = l.accept()
s = socket.create_connection(("127.0.0.1", int(sys.argv[1])))
def hin():
    while True:
        d = c.recv(65536)
        if not d: break
        s.sendall(d)
threading.Thread(target=hin, daemon=True).start()
flug = s.recv(65536)
s.settimeout(0.5)
try:
    while True:
        d = s.recv(65536)
        if not d: break
        flug += d
except socket.timeout:
    pass
s.settimeout(None)
n = 5 + int.from_bytes(flug[3:5], "big")
c.sendall(flug[:n]); time.sleep(0.3)
c.sendall(b"\x16\x03\x03\x00\x00" * 6000 + flug[n:])
while True:
    d = s.recv(65536)
    if not d: break
    c.sendall(d)
c.shutdown(socket.SHUT_WR); time.sleep(1)
PYEOF
  port=$((20000 + RANDOM % 30000))
  ( cd "$TMP" && exec openssl s_server -quiet -accept "127.0.0.1:$port" -cert cert.pem -key key.pem -WWW -tls1_2 ) > "$TMP/srv.log" 2>&1 &
  srv=$!
  for _ in $(seq 1 100); do ss -ltn 2>/dev/null | grep "127.0.0.1:$port " >/dev/null && break; sleep 0.1; done
  python3 "$TMP/relay.py" "$port" > "$TMP/relay.port" 2>"$TMP/relay.log" &
  relay=$!
  for _ in $(seq 1 100); do [ -s "$TMP/relay.port" ] && break; sleep 0.1; done
  ( ulimit -v 4000000; timeout 60 "$TMP/holen" "$(cat "$TMP/relay.port")" "$TMP/cert.der" 16384 ) > "$TMP/antwort"
  rc=$?
  kill "$srv" "$relay" 2>/dev/null; wait "$srv" "$relay" 2>/dev/null
  if [ "$rc" -eq 0 ] && tail -c "$GROESSE" "$TMP/antwort" | cmp -s - "$TMP/daten.txt"; then
    echo "PASS Handschlag: 30 KB in einem Stueck, $GROESSE Byte vollstaendig"
  else
    echo "FAIL Handschlag: rc=$rc (Handschlagfehler zaehlt als 0 - conn.rc)"
    FEHL=1
  fi
else
  echo "SKIP python3 fehlt: die Handschlagstelle ist NICHT gemessen"
fi
exit $FEHL
