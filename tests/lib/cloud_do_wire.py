#!/usr/bin/env python3
# tests/lib/cloud_do_wire.py — Hilfen fuer tests/cloud_do_wire_test.sh.
#
#   serve <port> <logfile> <anzahl>   Loopback-Server: nimmt <anzahl> Verbindungen
#                                     an, protokolliert je Anfrage eine JSON-Zeile
#                                     (Methode, Ziel, Kopfzeilen, Rumpf), antwortet
#                                     mit 204 oder — je Pfad — mit JSON-Rumpf.
#   patch <std-kopie>                 Biegt im KOPIERTEN std-Baum den Socket-Weg
#                                     der DO- und AWS-Transporte auf 127.0.0.1 um.
#                                     Alles darueber (Host, Pfad, Kopfzeilen,
#                                     Rumpf, Signatur) bleibt der echte Code.
#   sigv4 <logzeile-json>             Rechnet die SigV4-Authorization der
#                                     aufgezeichneten Anfrage unabhaengig nach
#                                     (hashlib/hmac) und meldet OK oder FALSCH.
#   presign <url> <secret>            Rechnet die Query-Signatur einer
#                                     Presign-URL unabhaengig nach.
#
# Nur Loopback, nur Fake-Schluessel. Kein Netzzugriff nach aussen.

import hashlib
import hmac
import json
import os
import socket
import sys
import urllib.parse

HERE = os.path.dirname(os.path.abspath(__file__))
PLACEHOLDER = "__CLOUD_DO_LOOPBACK_PORT__"


def sha256hex(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def hm(key: bytes, msg: str) -> bytes:
    return hmac.new(key, msg.encode(), hashlib.sha256).digest()


def signing_key(secret: str, date: str, region: str, service: str) -> bytes:
    k = hm(("AWS4" + secret).encode(), date)
    k = hm(k, region)
    k = hm(k, service)
    return hm(k, "aws4_request")


def uri_encode(s: str, keep_slash: bool) -> str:
    safe = "-_.~" + ("/" if keep_slash else "")
    return urllib.parse.quote(s, safe=safe)


def serve(port: int, logfile: str, count: int) -> None:
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", port))
    srv.listen(8)
    srv.settimeout(60)
    with open(logfile, "w") as log:
        for _ in range(count):
            conn, _addr = srv.accept()
            conn.settimeout(10)
            raw = b""
            while b"\r\n\r\n" not in raw:
                chunk = conn.recv(65536)
                if not chunk:
                    break
                raw += chunk
            head, _, rest = raw.partition(b"\r\n\r\n")
            lines = head.decode("latin-1").split("\r\n")
            method, target, _ver = lines[0].split(" ", 2)
            headers = {}
            for ln in lines[1:]:
                k, _, v = ln.partition(":")
                headers[k.strip().lower()] = v.strip()
            clen = int(headers.get("content-length", "0") or "0")
            body = rest
            while len(body) < clen:
                chunk = conn.recv(65536)
                if not chunk:
                    break
                body += chunk
            log.write(json.dumps({"method": method, "target": target,
                                  "headers": headers,
                                  "body": body.decode("latin-1")}) + "\n")
            log.flush()
            if target.endswith("/actions"):
                payload = b'{"action":{"id":7,"status":"in-progress","type":"resize","resource_id":1}}'
                reply = (b"HTTP/1.1 201 Created\r\nContent-Type: application/json\r\n"
                         b"Content-Length: " + str(len(payload)).encode() +
                         b"\r\nConnection: close\r\n\r\n" + payload)
            elif "digitaloceanspaces" in headers.get("host", ""):
                payload = (b"<?xml version=\"1.0\"?><ListBucketResult><Name>bkt</Name></ListBucketResult>"
                           if method == "GET" else b"")
                reply = (b"HTTP/1.1 200 OK\r\nContent-Length: " + str(len(payload)).encode() +
                         b"\r\nConnection: close\r\n\r\n" + payload)
            else:
                reply = b"HTTP/1.1 204 No Content\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            conn.sendall(reply)
            conn.close()
    srv.close()


def patch(std_copy: str, port: str) -> None:
    # 1. HTTPSSend (std.net.https) geht ueber 127.0.0.1 statt DNS+TLS. Alle
    #    Wege der Wolkenunits (AWS-Transport, Spaces-Schicht) enden dort.
    path = os.path.join(std_copy, "net/https.lyx")
    with open(path) as f:
        src = f.read()
    old = "pub fn HTTPSSend("
    if src.count(old) != 1:
        sys.exit("patch: HTTPSSend nicht eindeutig")
    src = src.replace(old, "pub fn HTTPSSendOrig(")
    src += "\n" + LOOPBACK_SRC.replace(PLACEHOLDER, port)
    src += "\npub fn HTTPSSend(req: HTTPRequest): HTTPResponse {\n    return LoopbackSend(req);\n}\n"
    with open(path, "w") as f:
        f.write(src)
    # 2. Der DO-Transport hat einen eigenen TLS-Weg (doSendTLS); er geht
    #    ebenfalls ueber HTTPSSend, also nur die Anfrage dorthin umlenken.
    path = os.path.join(std_copy, "cloud/digitalocean/transport.lyx")
    with open(path) as f:
        src = f.read()
    if src.count("fn doSendTLS(") != 1 or src.count("import std.net.types;") != 1:
        sys.exit("patch: DO-Transport nicht eindeutig")
    src = src.replace("fn doSendTLS(", "fn doSendTLSOrig(")
    # Eigene Kopie des Loopback-Sendens: der Transport importiert std.net.https
    # nicht (und soll es nicht muessen, FFI-Kapazitaeten der Unit).
    src += "\n" + LOOPBACK_SRC.replace(PLACEHOLDER, port)
    src += "\n" + DO_SHIM
    with open(path, "w") as f:
        f.write(src)


# Ersatz fuer den TLS-Weg: gleiche Anfrage (HTTPRequestBuild, Kopfzeilen,
# Host), nur der Socket geht an 127.0.0.1:<Port>. Antwort wird mit dem
# echten HTTPParseResponse ausgewertet.
LOOPBACK_SRC = r'''
fn LoopbackSend(req: HTTPRequest): HTTPResponse {
    var resp: HTTPResponse;
    resp.statusCode := 0; resp.statusText := 0; resp.headerCount := 0;
    resp.contentLength := 0; resp.bodyPtr := 0; resp.bodySize := 0;
    resp.headersRaw := 0; resp.headersSize := 0;
    var reqBuf: int64 := HTTPRequestBuild(req);
    if (reqBuf == 0) { return resp; }
    var allocSize: int64 := peek64(reqBuf);
    var reqSize: int64 := peek64(reqBuf + 8);
    var conn: TCPConn := TCPConnectMitZeitlimit(IPPack(127, 0, 0, 1), __CLOUD_DO_LOOPBACK_PORT__, 5000);
    if (conn.fd < 0) { munmap(reqBuf, allocSize); return resp; }
    sys_write(conn.fd, reqBuf + 16, reqSize);
    munmap(reqBuf, allocSize);
    var cap: int64 := 1048576;
    var buf: int64 := mmap(0, cap, PROT_RW, MAP_ANON, FD_NONE, 0);
    var total: int64 := 0;
    var r: int64 := 1;
    while (r > 0 && total < cap) {
        r := sys_read(conn.fd, buf + total, cap - total);
        if (r > 0) { total := total + r; }
    }
    sys_close(conn.fd);
    return HTTPParseResponse(resp, buf, total);
}
'''

# Im DO-Transport liegt die Anfrage schon als Teile vor (method, host, path,
# hdrs, body, bodyLen); dieselbe Umsetzung wie doSendTLS.
DO_SHIM = r'''
fn doSendTLS(method: int64, host: int64, path: int64,
             hdrs: int64, body: int64, bodyLen: int64): HTTPResponse {
    var req: HTTPRequest;
    req.method := method; req.host := host; req.path := path;
    req.port := 443; req.headers := hdrs; req.body := body; req.bodySize := bodyLen;
    return LoopbackSend(req);
}
'''


def check_sigv4(line: str) -> int:
    rec = json.loads(line)
    h = rec["headers"]
    auth = h.get("authorization", "")
    if not auth.startswith("AWS4-HMAC-SHA256 "):
        print("FALSCH: kein SigV4-Authorization-Header:", auth[:80])
        return 1
    parts = dict(p.strip().split("=", 1) for p in auth[len("AWS4-HMAC-SHA256 "):].split(","))
    cred = parts["Credential"]
    access, scope = cred.split("/", 1)
    date, region, service, _term = scope.split("/")
    signed = parts["SignedHeaders"]
    sig_sent = parts["Signature"]
    amz_date = h.get("x-amz-date", "")
    canon_h = ""
    for name in signed.split(";"):
        val = h.get(name, "")
        canon_h += name + ":" + val + "\n"
    path, _, query = rec["target"].partition("?")
    body = rec["body"].encode("latin-1")
    canon = "\n".join([rec["method"], path, query, canon_h, signed,
                       h.get("x-amz-content-sha256", "")])
    sts = "\n".join(["AWS4-HMAC-SHA256", amz_date,
                     "/".join([date, region, service, "aws4_request"]),
                     sha256hex(canon.encode())])
    key = signing_key(os.environ["CLOUD_DO_TEST_SECRET"], date, region, service)
    sig = hmac.new(key, sts.encode(), hashlib.sha256).hexdigest()
    ok_body = h.get("x-amz-content-sha256", "") == sha256hex(body)
    ok = sig == sig_sent and ok_body and access == os.environ["CLOUD_DO_TEST_KEY"]
    print(("OK" if ok else "FALSCH") + " sigv4 " + rec["method"] + " " + rec["target"]
          + " sig=" + sig_sent[:16] + " ref=" + sig[:16] + " payloadhash=" + str(ok_body))
    return 0 if ok else 1


def check_presign(url: str, secret: str) -> int:
    u = urllib.parse.urlsplit(url)
    q = urllib.parse.parse_qsl(u.query, keep_blank_values=True)
    qd = dict(q)
    sig_sent = qd.pop("X-Amz-Signature")
    cred = qd["X-Amz-Credential"]
    access, scope = cred.split("/", 1)
    date, region, service, _ = scope.split("/")
    amz_date = qd["X-Amz-Date"]
    # Kanonische Query: alle Parameter ohne Signatur, sortiert, RFC-3986-kodiert.
    canon_q = "&".join(uri_encode(k, False) + "=" + uri_encode(v, False)
                       for k, v in sorted(qd.items()))
    host = u.netloc
    canon = "\n".join(["GET", u.path, canon_q, "host:" + host + "\n",
                       "host", "UNSIGNED-PAYLOAD"])
    sts = "\n".join(["AWS4-HMAC-SHA256", amz_date,
                     "/".join([date, region, service, "aws4_request"]),
                     sha256hex(canon.encode())])
    key = signing_key(secret, date, region, service)
    sig = hmac.new(key, sts.encode(), hashlib.sha256).hexdigest()
    ok = sig == sig_sent and access == os.environ.get("CLOUD_DO_TEST_KEY", access)
    print(("OK" if ok else "FALSCH") + " presign sig=" + sig_sent[:16] + " ref=" + sig[:16])
    return 0 if ok else 1


def expect(logfile: str, specfile: str) -> int:
    """Vergleicht je aufgezeichneter Anfrage Methode, Ziel und Rumpf mit der
    Spezifikation (eine Zeile je Anfrage: METHODE<TAB>ZIEL<TAB>RUMPF; RUMPF '*'
    = nicht pruefen). Eine Anfrage mehr oder weniger ist ein Fehler."""
    with open(logfile) as f:
        recs = [json.loads(ln) for ln in f if ln.strip()]
    with open(specfile) as f:
        spec = [ln.rstrip("\n").split("\t") for ln in f if ln.strip()]
    if len(recs) != len(spec):
        print("FALSCH Anzahl: %d Anfragen, %d erwartet" % (len(recs), len(spec)))
        return 1
    bad = 0
    for i, (rec, (method, target, body)) in enumerate(zip(recs, spec)):
        got = (rec["method"], rec["target"], rec["body"])
        if got[0] != method or got[1] != target or (body != "*" and got[2] != body):
            print("FALSCH #%d: erhalten %r, erwartet %r" % (i + 1, got, (method, target, body)))
            bad += 1
    if bad == 0:
        print("OK %d Anfragen stimmen" % len(recs))
    return 1 if bad else 0


def main(argv: list) -> int:
    cmd = argv[1]
    if cmd == "serve":
        serve(int(argv[2]), argv[3], int(argv[4]))
        return 0
    if cmd == "patch":
        std_copy, port = argv[2], argv[3]
        patch(std_copy, port)
        return 0
    if cmd == "sigv4":
        return check_sigv4(argv[2])
    if cmd == "expect":
        return expect(argv[2], argv[3])
    if cmd == "presign":
        return check_presign(argv[2], argv[3])
    sys.exit("unbekannter Befehl: " + cmd)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
