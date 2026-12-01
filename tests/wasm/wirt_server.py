#!/usr/bin/env python3
"""tests/wasm/wirt_server.py — #2121: winziger HTTP-Server für die Browserläufe.

Liefert Seite, Modul und Vektordateien aus und nimmt das Ergebnis per POST
auf /ergebnis an. Der Server urteilt nicht; er schreibt die Zeile auf stdout
und beendet sich, sobald sie da ist (oder nach --frist Sekunden).

Grund für den POST: ein kopfloser Firefox gibt kein DOM heraus, und
`--dump-dom` gibt es nur in Chrome. Mit dem POST urteilen beide Browser über
denselben Weg.
"""
import argparse, http.server, os, socketserver, sys, threading, time

ap = argparse.ArgumentParser()
ap.add_argument("--port", type=int, default=0)
ap.add_argument("--wurzel", required=True)
ap.add_argument("--frist", type=int, default=600)
a = ap.parse_args()

ergebnis = []

class H(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kw):
        super().__init__(*args, directory=a.wurzel, **kw)
    def do_POST(self):
        n = int(self.headers.get('Content-Length', 0))
        ergebnis.append(self.rfile.read(n).decode('utf-8', 'replace'))
        self.send_response(204); self.end_headers()
    def log_message(self, *args):
        pass
    def guess_type(self, path):
        # instantiateStreaming lehnt alles ab, was nicht application/wasm
        # ist ("Incorrect response MIME type") -- und .mjs darf nicht als
        # text/plain kommen, sonst laedt der Browser das Modul nicht.
        # Ein zusaetzlicher send_header in end_headers reicht NICHT: dann
        # steht der Typ zweimal im Kopf und der strengere gewinnt nicht.
        if path.endswith('.wasm'): return 'application/wasm'
        if path.endswith('.mjs'):  return 'text/javascript'
        return super().guess_type(path)

class S(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True

srv = S(("127.0.0.1", a.port), H)
port = srv.server_address[1]
print("PORT " + str(port), flush=True)
threading.Thread(target=srv.serve_forever, daemon=True).start()

ende = time.time() + a.frist
while not ergebnis and time.time() < ende:
    time.sleep(0.2)
srv.shutdown()
if ergebnis:
    print(ergebnis[0], flush=True)
    sys.exit(0)
print("ERGEBNIS keines -- der Browser hat sich in " + str(a.frist) + " s nicht gemeldet", flush=True)
sys.exit(1)
