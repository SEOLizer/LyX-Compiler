#!/usr/bin/env python3
# tests/lib/cloud_wire_check.py — Testserver und Prüfer für std.cloud (#3331, #3349).
#
# Fehlerbericht (Folge-Issue): std/net/http.lyx HTTPBodyRest liefert 0, wenn die
# erste Lesung das Kopfende nicht enthält; ein getrennt eintreffender Rumpf geht
# dann verloren (Status 200, Rumpf leer). Der Testserver umgeht das mit EINEM
# Schreibvorgang je Antwort.
#
#   python3 -I cloud_wire_check.py serve LOG PORTFILE
#       Lokaler HTTP-Server auf 127.0.0.1 (Port 0 = frei). Jede Anfrage wird als
#       eine JSON-Zeile in LOG geschrieben (Methode, Ziel, Kopfzeilen, Rumpf),
#       die Antwort ist fest je Route. Schreibt den Port nach PORTFILE.
#   python3 -I cloud_wire_check.py check LOG BUNDLEDIR OUT
#       Prüft die aufgezeichneten Anfragen und die Ausgabe des Lyx-Programms
#       (OUT, Zeilen NAME=WERT). Gibt PASS/FAIL je Pruefung aus, Exit 1 bei FAIL.
#
# Die SigV4-Pruefung rechnet die Signatur unabhaengig nach: aus Methode, Pfad,
# den SIGNIERTEN Kopfzeilen (SignedHeaders) und dem Rumpf. Stimmt sie nicht,
# hat der Client etwas gesendet, das nicht signiert ist, oder umgekehrt.

import base64, hashlib, hmac, json, os, re, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import urlsplit, parse_qs

BOUNDARY = "LyxPagesBoundary12345"
LOG = None

def _xml(s):
    return ("<?xml version=\"1.0\"?>" + s).encode()

class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"

    def log_message(self, *a):
        pass

    def _route(self, method, target, body):
        u = urlsplit(target)
        qs = parse_qs(u.query, keep_blank_values=True)
        if u.path.startswith("/client/v4/"):
            if method == "POST" and u.path.endswith("/deployments"):
                return 200, {}, json.dumps({"success": True, "errors": [], "messages": [],
                    "result": {"id": "dep1", "short_id": "d1", "project_id": "p1",
                               "project_name": "proj", "environment": "production",
                               "url": "https://d1.example.invalid"}}).encode()
            if method == "DELETE" and u.path.endswith("/bulk"):
                return 200, {}, b'{"success":true,"errors":[],"messages":[],"result":{}}'
            return 404, {}, b'{"success":false,"errors":[{"code":1,"message":"unrouted"}],"messages":[],"result":null}'
        if "uploadId" in qs:
            if method == "DELETE":
                return 204, {}, b""
            if method == "POST" and qs["uploadId"][0] == "UP-FAIL":
                return 404, {}, _xml("<Error><Code>NoSuchUpload</Code></Error>")
            if method == "POST":
                return 200, {}, _xml("<CompleteMultipartUploadResult><Key>obj.bin</Key></CompleteMultipartUploadResult>")
        if "uploads" in qs and method == "POST":
            return 200, {}, _xml("<InitiateMultipartUploadResult><UploadId>UP-TEST-1</UploadId></InitiateMultipartUploadResult>")
        if "partNumber" in qs and method == "PUT":
            n = qs["partNumber"][0]
            return 200, {"ETag": '"etag-%s"' % n}, b""
        if method == "POST" and u.path == "/":
            return 200, {}, b'{"Item":{}}'
        return 404, {}, b"<Error><Code>Unrouted</Code></Error>"

    def _handle(self):
        n = int(self.headers.get("Content-Length", 0) or 0)
        body = self.rfile.read(n) if n else b""
        rec = {"method": self.command, "target": self.path,
               "headers": [[k, v] for k, v in self.headers.items()],
               "body_b64": base64.b64encode(body).decode()}
        with open(LOG, "a") as f:
            f.write(json.dumps(rec) + "\n")
        status, hdrs, payload = self._route(self.command, self.path, body)
        # Antwort in EINEM Schreibvorgang. Getrennt geschrieben, kommt der Kopf
        # manchmal allein an, und std.net.http liest den Rumpf dann nicht nach
        # (Fehlerbericht, siehe Testkopf); der Test waere sonst zufaellig.
        head = ["HTTP/1.0 %d X" % status]
        for k, v in hdrs.items():
            head.append("%s: %s" % (k, v))
        head.append("Content-Length: %d" % len(payload))
        head.append("Connection: close")
        self.wfile.write(("\r\n".join(head) + "\r\n\r\n").encode() + payload)
        self.wfile.flush()

    do_GET = do_POST = do_PUT = do_DELETE = do_HEAD = _handle

def serve(log, portfile):
    global LOG
    LOG = log
    open(log, "w").close()
    srv = HTTPServer(("127.0.0.1", 0), Handler)
    with open(portfile + ".tmp", "w") as f:
        f.write(str(srv.server_address[1]))
    os.replace(portfile + ".tmp", portfile)
    srv.serve_forever()

# ── Prüfung ──────────────────────────────────────────────────────────────────

RESULTS = []

def ok(name, cond, why=""):
    RESULTS.append(bool(cond))
    print(("PASS " if cond else "FAIL ") + name + ("" if cond else ": " + why))

def hdr(rec, name):
    for k, v in rec["headers"]:
        if k.lower() == name.lower():
            return v
    return None

def sigv4_ok(rec, secret, region, service):
    auth = hdr(rec, "Authorization") or ""
    m = re.search(r"Credential=[^/]+/([^,]+), SignedHeaders=([^,]+), Signature=([0-9a-f]+)", auth)
    if not m:
        return False, "kein Authorization-Format: " + auth[:80]
    scope, signed_s, sig = m.group(1), m.group(2), m.group(3)
    signed = signed_s.split(";")
    body = base64.b64decode(rec["body_b64"])
    canon = "".join("%s:%s\n" % (n, hdr(rec, n).strip()) for n in signed)
    payload = hashlib.sha256(body).hexdigest()
    if hdr(rec, "x-amz-content-sha256") != payload:
        return False, "x-amz-content-sha256 stimmt nicht mit dem Rumpf"
    u = urlsplit(rec["target"])
    # Kanonische Query: Paare sortiert, ein Wert fehlt -> "k=" (SigV4)
    pairs = []
    for part in (u.query.split("&") if u.query else []):
        k, _, v = part.partition("=")
        pairs.append("%s=%s" % (k, v))
    cq = "&".join(sorted(pairs))
    creq = "\n".join([rec["method"], u.path, cq, canon, signed_s, payload])
    amzdate = hdr(rec, "x-amz-date")
    sts = "\n".join(["AWS4-HMAC-SHA256", amzdate, scope, hashlib.sha256(creq.encode()).hexdigest()])
    k = ("AWS4" + secret).encode()
    for part in [amzdate[:8], region, service, "aws4_request"]:
        k = hmac.new(k, part.encode(), hashlib.sha256).digest()
    want = hmac.new(k, sts.encode(), hashlib.sha256).hexdigest()
    return want == sig, "Signatur %s erwartet %s (SignedHeaders=%s)" % (sig[:12], want[:12], signed_s)

def parts_of(rec):
    ct = hdr(rec, "Content-Type") or ""
    b = re.search(r"boundary=(\S+)", ct).group(1).encode()
    out = []
    for raw in base64.b64decode(rec["body_b64"]).split(b"--" + b):
        raw = raw
        if raw.startswith(b"\r\n"):
            raw = raw[2:]
        if raw in (b"", b"--\r\n", b"--") or raw.startswith(b"--"):
            continue
        head, _, data = raw.partition(b"\r\n\r\n")
        if data.endswith(b"\r\n"):
            data = data[:-2]
        name = re.search(rb'name="([^"]*)"', head)
        out.append((name.group(1).decode() if name else None, data))
    return out

def read_out(path):
    d = {}
    if os.path.exists(path):
        for line in open(path, encoding="utf-8", errors="replace"):
            if "=" in line:
                k, _, v = line.rstrip("\n").partition("=")
                d[k] = v
    return d

def check(log, bundle, outpath):
    recs = [json.loads(l) for l in open(log) if l.strip()]
    out = read_out(outpath)
    body = lambda r: base64.b64decode(r["body_b64"])

    # --- #3331: AWSJSONRequest ---
    j = [r for r in recs if r["method"] == "POST" and urlsplit(r["target"]).path == "/"
         and hdr(r, "X-Amz-Target") is not None]
    ok("aws_json_target_gesendet", len(j) == 1 and hdr(j[0], "X-Amz-Target") == "DynamoDB_20120810.GetItem",
       "X-Amz-Target: %r" % (hdr(j[0], "X-Amz-Target") if j else None))
    ok("aws_json_content_type", j and hdr(j[0], "Content-Type") == "application/x-amz-json-1.0",
       "Content-Type: %r" % (hdr(j[0], "Content-Type") if j else None))
    if j:
        auth = hdr(j[0], "Authorization") or ""
        sh = re.search(r"SignedHeaders=([^,]+)", auth)
        sh = sh.group(1).split(";") if sh else []
        ok("aws_json_in_signedheaders", "x-amz-target" in sh and "content-type" in sh,
           "SignedHeaders=%s" % sh)
        good, why = sigv4_ok(j[0], "secret-test-only", "us-east-1", "dynamodb")
        ok("aws_json_signatur_stimmt", good, why)
        ok("aws_json_rumpf", body(j[0]) == b'{"TableName":"t1"}', repr(body(j[0])))
    else:
        ok("aws_json_in_signedheaders", False, "keine JSON-Anfrage")
        ok("aws_json_signatur_stimmt", False, "keine JSON-Anfrage")
        ok("aws_json_rumpf", False, "keine JSON-Anfrage")

    # --- #3331: R2-Multipart ueber S3-API ---
    ok("r2_start_id", out.get("R2_UPLOAD_ID") == "UP-TEST-1", "R2_UPLOAD_ID=%r" % out.get("R2_UPLOAD_ID"))
    starts = [r for r in recs if r["method"] == "POST" and "uploads" in urlsplit(r["target"]).query]
    ok("r2_start_request", len(starts) == 2 and urlsplit(starts[0]["target"]).path == "/bkt/obj.bin",
       "Initiate-Anfragen: %d" % len(starts))
    p1 = [r for r in recs if r["method"] == "PUT" and "partNumber=1" in r["target"]]
    p2 = [r for r in recs if r["method"] == "PUT" and "partNumber=2" in r["target"]]
    ok("r2_part1_nutzdaten", len(p1) == 1 and body(p1[0]) == b"AAAAA" and "uploadId=UP-TEST-1" in p1[0]["target"],
       "part1=%r" % (body(p1[0]) if p1 else None))
    ok("r2_part2_nutzdaten", len(p2) == 1 and body(p2[0]) == b"BBBBBBB", "part2=%r" % (body(p2[0]) if p2 else None))
    comp = [r for r in recs if r["method"] == "POST" and "uploadId=UP-TEST-1" in r["target"]]
    cx = body(comp[0]).decode() if comp else ""
    ok("r2_complete_etags", '<PartNumber>1</PartNumber><ETag>"etag-1"</ETag>' in cx
       and '<PartNumber>2</PartNumber><ETag>"etag-2"</ETag>' in cx, "Complete-Rumpf: %r" % cx[:200])
    ok("r2_complete_erfolg", out.get("R2_COMPLETE_OK") == "1", "R2_COMPLETE_OK=%r" % out.get("R2_COMPLETE_OK"))
    # Gegenprobe: ein abgelehnter Abschluss (404) darf NICHT als Erfolg gelten
    ok("r2_complete_abgelehnt_ist_0", out.get("R2_COMPLETE_BAD") == "0",
       "R2_COMPLETE_BAD=%r" % out.get("R2_COMPLETE_BAD"))
    ab = [r for r in recs if r["method"] == "DELETE" and "uploadId=" in r["target"]]
    ok("r2_abort_request", len(ab) == 1 and out.get("R2_ABORT_OK") == "1",
       "DELETE-Anfragen %d, R2_ABORT_OK=%r" % (len(ab), out.get("R2_ABORT_OK")))
    # SigV4 fuer JEDE signierte Anfrage (S3 ohne Zusatzkopfzeilen, Query, JSON)
    signed = [r for r in recs if (hdr(r, "Authorization") or "").startswith("AWS4-HMAC-SHA256")]
    bad = []
    for r in signed:
        svc = re.search(r"/([a-z0-9-]+)/aws4_request", hdr(r, "Authorization")).group(1)
        good, why = sigv4_ok(r, "secret-test-only", "us-east-1", svc)
        if not good:
            bad.append("%s %s: %s" % (r["method"], r["target"], why))
    ok("sigv4_alle_anfragen", signed and not bad, "; ".join(bad) or "keine signierten Anfragen")
    ok("r2_public_url", out.get("R2_PUBLIC_URL") == "https://pub-abc.r2.dev/a/b.txt",
       "R2_PUBLIC_URL=%r" % out.get("R2_PUBLIC_URL"))

    # --- #3349: PagesDeployDir ---
    dep = [r for r in recs if "/deployments" in r["target"]]
    ok("pages_eine_post_anfrage", len(dep) == 1 and dep[0]["method"] == "POST",
       "Anfragen: %s" % [(r["method"], r["target"]) for r in dep])
    expected = {}
    for root, _, files in os.walk(bundle):
        for f in files:
            full = os.path.join(root, f)
            rel = os.path.relpath(full, bundle)
            expected["/" + rel.replace(os.sep, "/")] = open(full, "rb").read()
    if dep:
        got = {}
        branch = None
        for name, data in parts_of(dep[0]):
            if name == "branch":
                branch = data.decode()
            elif name is not None:
                got[name] = data
        ok("pages_alle_dateien", set(got) == set(expected),
           "fehlend=%s zusaetzlich=%s" % (sorted(set(expected) - set(got)), sorted(set(got) - set(expected))))
        same = all(got.get(k) == v for k, v in expected.items())
        ok("pages_inhalte_gleich", same, "Inhalt weicht ab bei: %s" %
           [k for k, v in expected.items() if got.get(k) != v])
        ok("pages_branch", branch == "main", "branch=%r" % branch)
    else:
        ok("pages_alle_dateien", False, "keine Deploy-Anfrage")
        ok("pages_inhalte_gleich", False, "keine Deploy-Anfrage")
        ok("pages_branch", False, "keine Deploy-Anfrage")
    ok("pages_deploy_id", out.get("PAGES_DEPLOY_ID") == "dep1", "PAGES_DEPLOY_ID=%r" % out.get("PAGES_DEPLOY_ID"))

    # --- #3349: KV-Bulk-Delete ---
    kv = [r for r in recs if "/storage/kv/namespaces/NS1/bulk" in r["target"]]
    ok("kv_bulk_eine_anfrage_delete", len(kv) == 1 and kv[0]["method"] == "DELETE",
       "Anfragen: %s" % [r["method"] for r in kv])
    ok("kv_bulk_body", kv and json.loads(body(kv[0]).decode()) == ["k1", "k2"],
       "Rumpf=%r" % (body(kv[0]) if kv else None))
    ok("kv_bulk_erfolg", out.get("KV_BULK_DELETE_OK") == "1", "KV_BULK_DELETE_OK=%r" % out.get("KV_BULK_DELETE_OK"))

    # --- #3349: GCRServiceInvoke, Dienst-URL aus dem Dienstobjekt ---
    ok("gcr_host_aus_uri", out.get("GCR_HOST") == "svc-abc.a.run.app", "GCR_HOST=%r" % out.get("GCR_HOST"))
    ok("gcr_ohne_uri_meldet_0", out.get("GCR_NO_URI") == "1", "GCR_NO_URI=%r" % out.get("GCR_NO_URI"))

    print("SUMMARY %d/%d" % (sum(RESULTS), len(RESULTS)))
    return 0 if all(RESULTS) and RESULTS else 1

if __name__ == "__main__":
    if sys.argv[1] == "serve":
        serve(sys.argv[2], sys.argv[3])
    elif sys.argv[1] == "check":
        sys.exit(check(sys.argv[2], sys.argv[3], sys.argv[4]))
