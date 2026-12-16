#!/usr/bin/env bash
# tests/net_http_zerstueckelt_3366_test.sh — #3366: HTTPSend bei zerstueckelter Antwort.
#
# Der Server schreibt jede Antwort in kleinen Stuecken mit Pausen, sodass das
# Kopfende (CRLFCRLF) NICHT in der ersten Lesung liegt und gechunkte Rumpfe
# ueber mehrere Lesungen kommen. Vor dem Fix: Status 200, Rumpf leer (bzw.
# nur das erste Stueck). Gemessen wird der Rumpfinhalt, nicht nur der Status.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; PASS=0; FAIL=0; SRVPID=""
aufraeumen() { [ -n "$SRVPID" ] && kill "$SRVPID" 2>/dev/null; rm -rf "$TMP"; }
trap aufraeumen EXIT
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
command -v python3 >/dev/null 2>&1 || { echo "SKIP kein python3"; echo "--- 0 PASS, 0 FAIL"; exit 0; }

python3 -I - "$TMP/port" >/dev/null 2>&1 <<'PY' &
import socket, sys, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 0)); open(sys.argv[1], "w").write(str(s.getsockname()[1])); s.listen(8)
B = b"ABCDEFGHIJ" * 30
def stuecke(c, parts):
    for p in parts:
        c.sendall(p); time.sleep(0.15)
while True:
    c, _ = s.accept()
    req = c.recv(65536)
    path = req.split(b" ")[1]
    try:
        if path == b"/cl":      # Kopf mitten im CRLFCRLF geteilt, Rumpf danach
            h = b"HTTP/1.1 200 OK\r\nContent-Length: %d\r\n\r\n" % len(B)
            stuecke(c, [h[:20], h[20:-2], h[-2:] + B[:100], B[100:]])
        elif path == b"/leer":  # Kopfende genau am Pufferende, kein Rumpf
            stuecke(c, [b"HTTP/1.1 204 No Content\r\nX-A: 1\r", b"\n\r\n"])
        elif path == b"/chunk": # gechunkt, Chunks einzeln
            stuecke(c, [b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n",
                        b"A\r\n" + B[:10] + b"\r\n", b"14\r\n" + B[10:30] + b"\r\n",
                        b"5\r\n" + B[30:35] + b"\r\n0\r\n\r\n"])
    finally:
        c.close()
PY
SRVPID=$!
for _ in $(seq 1 50); do [ -s "$TMP/port" ] && break; sleep 0.1; done
[ -s "$TMP/port" ] || { echo "FAIL Testserver startet nicht"; exit 1; }
PORT="$(cat "$TMP/port")"

cat > "$TMP/t.lyx" <<LYX
import std.net.http;
import std.io;
fn show(p: pchar) {
  var r: HTTPResponse := HTTPGetPort(p);
  PrintStr("status="); PrintInt(r.statusCode); PrintStr(" len="); PrintInt(r.bodySize); PrintStr(" body=");
  if (r.bodyPtr != 0) { PrintStr(r.bodyPtr as pchar); }
  PrintStr("\n");
  HTTPResponseFree(r);
}
fn main(): int64 {
  show("/cl"); show("/leer"); show("/chunk");
  return 0;
}
LYX
# Port ist in HTTPGet fest (80): eigene Anfrage mit Port bauen.
python3 -I - "$TMP/t.lyx" "$PORT" <<'PY'
import sys
p=sys.argv[1]; s=open(p).read()
s=s.replace('var r: HTTPResponse := HTTPGetPort(p);',
 'var q: HTTPRequest; q.method := HTTP_GET; q.host := "127.0.0.1" as int64; q.path := p as int64; q.port := %s; q.headers := 0; q.body := 0; q.bodySize := 0;\n  var r: HTTPResponse := HTTPSend(q);' % sys.argv[2])
open(p,'w').write(s)
PY
if ! "$LYXC" --std-path="$ROOT" "$TMP/t.lyx" -o "$TMP/t" >"$TMP/b.log" 2>&1; then
  no "uebersetzen" "$(tail -3 "$TMP/b.log")"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
OUT="$( ulimit -v 4000000; timeout 30 "$TMP/t" 2>&1 )"
echo "$OUT" | grep -q "^status=200 len=300 body=ABCDEFGHIJABCDEFGHIJ" && ok "Content-Length, Kopf zerstueckelt: voller Rumpf (300 Byte)" || no "Content-Length" "$OUT"
echo "$OUT" | grep -q "^status=204 len=0" && ok "Kopfende am Stueckende, ohne Rumpf: Status 204" || no "leer" "$OUT"
echo "$OUT" | grep -q "^status=200 len=35 body=ABCDEFGHIJABCDEFGHIJABCDEFGHIJABCDE\$" && ok "gechunkt in Stuecken: voller Rumpf (35 Byte)" || no "chunked" "$OUT"
echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
