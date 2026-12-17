#!/usr/bin/env bash
# #3000 DNS-Fehlerkennungen, #3001 HTTP-Zeitgrenze, #3111 GCSDownloadRange.
# Alles gegen 127.0.0.1; kein Netz noetig.
. "$(dirname "$0")/lib/s1_kopf.sh"
command -v python3 >/dev/null 2>&1 || { echo "FAIL python3 fehlt"; exit 1; }
SRV=""; trap 'kill $SRV 2>/dev/null; rm -rf "$TMP"' EXIT

# kopie <name> -- eigener std-Baum fuer die Eingriffe unten
kopie() { mkdir -p "$TMP/$1"; cp -r "$STD/std" "$TMP/$1/std"; ln -s "$STD/src" "$TMP/$1/src"; }

# ── DNS: der Port 53 ist fest und unprivilegiert nicht belegbar ──────────────
# warte <datei> -- bis der Hintergrunddienst seine Portzeile geschrieben hat
warte() { local i=0; while [ ! -s "$1" ] && [ $i -lt 300 ]; do sleep 0.1; i=$((i+1)); done; [ -s "$1" ]; }
cat > "$TMP/dns.py" <<'P'
import socket, sys, struct
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 0))
print(s.getsockname()[1], flush=True)
while True:
    q, a = s.recvfrom(512)
    name = q[12:]
    if b"stumm" in name: continue
    kopf, frage = q[:2], q[12:]
    if b"ohneqr" in name: s.sendto(kopf + struct.pack(">5H", 0x0100, 1, 0, 0, 0) + frage, a); continue
    if b"fehlt" in name: s.sendto(kopf + struct.pack(">5H", 0x8183, 1, 0, 0, 0) + frage, a); continue
    s.sendto(kopf + struct.pack(">5H", 0x8180, 1, 1, 0, 0) + frage +
             struct.pack(">HHHIH", 0xC00C, 1, 1, 300, 4) + bytes([10, 1, 2, 3]), a)
P
python3 -I "$TMP/dns.py" >"$TMP/dns.srv" 2>&1 & SRV="$SRV $!"
warte "$TMP/dns.srv" || nok "DNS-Gegenstelle startet nicht"
read -r PORT < "$TMP/dns.srv"
kopie dnsbaum
sed -i "s/^pub con DNS_PORT: int64 := 53;/pub con DNS_PORT: int64 := ${PORT:-1};/" "$TMP/dnsbaum/std/net/dns.lyx"
cat > "$TMP/dns.lyx" <<'L'
unit dns;
import std.net.dns;
import std.net.socket;
import std.alloc;
fn frage(n: pchar, host: pchar, len: int64) {
  var r: int64 := mmap(0, 4096, MMAP_PROT_RW, MMAP_ANON, -1, 0);
  var ok: bool := DNSResolveEx(host as int64, len, IPPack(127, 0, 0, 1), 1, r);
  PrintStr(n); PrintStr("="c);
  if (ok) { PrintStr("1 "c); } else { PrintStr("0 "c); }
  PrintStr(IntToStr(peek64(r + 24))); PrintStr(" "c);
  PrintLn(IntToStr(DNSResultGetTTL(r)));
}
fn main(): int64 {
  frage("stumm"c, "stumm.test"c, 10);
  frage("ohneqr"c, "ohneqr.test"c, 11);
  frage("fehlt"c, "fehlt.test"c, 10);
  frage("da"c, "da.test"c, 7);
  return 0;
}
L
if baue dns "$TMP/dnsbaum"; then
  lauf dns
  soll dns "stumm=0 -1 0"  "keine Antwort: rcode -1"
  soll dns "ohneqr=0 -2 0" "Antwort ohne QR-Bit: rcode -2"
  soll dns "fehlt=0 3 0"   "NXDOMAIN: rcode 3"
  soll dns "da=1 0 300"    "Treffer: rcode 0, TTL 300"
fi

# ── HTTP ─────────────────────────────────────────────────────────────────────
cat > "$TMP/http.py" <<'P'
import socket, threading, time, sys
def hoere(backlog):
    s = socket.socket(); s.bind(("127.0.0.1", 0)); s.listen(backlog); return s
stumm, gut, voll = hoere(16), hoere(16), hoere(0)
halter = []
for _ in range(4):                       # Warteschlange fuellen
    c = socket.socket(); c.setblocking(False); c.connect_ex(voll.getsockname()); halter.append(c)
def antworte():
    while True:
        c, _ = gut.accept(); c.recv(4096)
        c.sendall(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok"); c.close()
threading.Thread(target=antworte, daemon=True).start()
print(stumm.getsockname()[1], gut.getsockname()[1], voll.getsockname()[1], flush=True)
while True: halter.append(stumm.accept())
P
python3 -I "$TMP/http.py" >"$TMP/http.ports" 2>&1 & SRV="$SRV $!"
warte "$TMP/http.ports" || nok "HTTP-Gegenstelle startet nicht"
read -r P_STUMM P_GUT P_VOLL < "$TMP/http.ports"
cat > "$TMP/http.lyx" <<L
unit http;
import std.net.http;
import std.os;
fn hole(n: pchar, port: int64) {
  var r: HTTPRequest;
  r.method := HTTP_GET; r.host := "127.0.0.1"c as int64; r.path := "/"c as int64;
  r.port := port; r.headers := 0; r.body := 0; r.bodySize := 0;
  var t: int64 := unix_time();
  var a: HTTPResponse := HTTPSend(r);
  var d: int64 := unix_time() - t;
  PrintStr(n); PrintStr("="c); PrintStr(IntToStr(a.statusCode));
  if (d <= 5) { PrintLn(" rechtzeitig"c); } else { PrintLn(" zu spaet"c); }
}
fn main(): int64 {
  PrintStr("vorgabe="c); PrintLn(IntToStr(HTTPTimeout()));
  HTTPSetTimeout(1000);
  hole("stumm"c, $P_STUMM);
  hole("voll"c, $P_VOLL);
  hole("gut"c, $P_GUT);
  return 0;
}
L
if baue http; then
  lauf http
  soll http "vorgabe=30000"         "Vorgabe 30 s"
  soll http "stumm=0 rechtzeitig"   "stiller Server: Zeitgrenze beim Lesen"
  soll http "voll=0 rechtzeitig"    "volle Warteschlange: Zeitgrenze beim Verbinden"
  soll http "gut=200 rechtzeitig"   "antwortender Server bleibt 200"
fi

# ── GCS: statt zu senden, gibt die Kopie den Kopfblock aus ───────────────────
kopie gcsbaum
python3 -I - "$TMP/gcsbaum/std/cloud/gcp/transport.lyx" <<'P'
import sys, re
p = sys.argv[1]; s = open(p).read()
a = 0
for alt, neu in (("    var ip: int64 := GetHostByName(host as pchar);\n    if (ip == 0) { return r; }\n", ""),
                 ("    var tcpConn: TCPConn := TCPConnect(ip, 443);\n    if (tcpConn.fd < 0) { return r; }\n", "    var tcpConn: TCPConn;\n"),
                 ("    var tlsConn: TLSConn   := TLSConnect(tlsCtx, tcpConn.fd, host as pchar);\n", "    var tlsConn: TLSConn;\n"),
                 ("    if (tlsConn.connected == 0) {\n        TLSFree(tlsCtx); sys_close(tcpConn.fd); return r;\n    }\n", "")):
    a += s.count(alt); s = s.replace(alt, neu)
s, b = re.subn(r"    poke8\(hdrBuf \+ pos, 0\);\n", "    poke8(hdrBuf + pos, 0);\n    PrintStr(hdrBuf as pchar);\n    r.statusCode := 200;\n    return r;\n", s, count=1)
# #3381: das Token wird nicht mehr in eine Variable gelegt, sondern an gcpRequestTok durchgereicht.
s, c = re.subn(r"GCPGetToken\(c\.credsPtr\)", '"tok"c as int64', s)
assert (a, b, c) == (4, 1, 1), (a, b, c)
open(p, "w").write(s)
P
cat > "$TMP/gcs.lyx" <<'L'
unit gcs;
import std.cloud.gcp.transport;
import std.cloud.gcp.storage;
fn main(): int64 {
  var c: GCSConn;
  c.client := GCPClientNew(0, "p"c, "localhost"c);
  PrintLn("[teil]"c);
  var a: GCPResponse := GCSDownloadRange(c, "b"c, "o"c, 100, 199);
  PrintLn("[offen]"c);
  var b: GCPResponse := GCSDownloadRange(c, "b"c, "o"c, 100, -1);
  PrintLn("[unsinn]"c);
  var d: GCPResponse := GCSDownloadRange(c, "b"c, "o"c, 200, 100);
  PrintStr("status="c); PrintLn(IntToStr(d.statusCode));
  return 0;
}
L
if baue gcs "$TMP/gcsbaum"; then
  lauf gcs
  tr -d '\r' <"$TMP/gcs.out" | awk '/^\[/{t=$0;next} {print t" "$0}' >"$TMP/gcsz.out"
  soll gcsz "[teil] Range: bytes=100-199" "Range-Kopfzeile mit beiden Grenzen"
  soll gcsz "[offen] Range: bytes=100-"   "Range-Kopfzeile bis zum Ende"
  soll gcsz "[unsinn] status=416"         "verkehrter Bereich: 416"
  [ "$(grep -c '^\[unsinn\]' "$TMP/gcsz.out")" = 1 ] && ok "verkehrter Bereich sendet nichts" || nok "verkehrter Bereich sendet doch"
fi
ende
