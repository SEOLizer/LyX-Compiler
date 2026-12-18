#!/usr/bin/env python3
# Gegenstellen fuer tests/mail_tls_3456_test.sh (#3456): IMAP und SMTP mit
# implizitem TLS und mit STARTTLS, dazu die Abweisungsfaelle.
#
# Jede Gegenstelle nimmt EINE Verbindung an und schreibt in ihr LOGDATEI:
#   CMD <VERB> tls=<bool>     jede empfangene Befehlszeile (entschluesselt, wenn TLS steht)
#   LOGIN_PASS_SEEN=<bool> tls=<bool>   Passwort im LOGIN, wie der Server es sieht
#   DATA_EMPFANGEN            SMTP-Nachricht bis Punkt-Zeile angekommen
#   TLS fehler=<art>          Handschlag gescheitert (Gegenstelle sieht nichts)
#   RAW_BYTES=<n> PASS_IM_DRAHT=<bool> MARKER_IM_DRAHT=<bool>
#                             ALLE Bytes, die der Client gesendet hat, roh (vor
#                             und nach dem Handschlag). Das ist der Mitschnitt.
#
# Modi:
#   imaps          IMAP, TLS vom ersten Byte an (993)
#   imap_starttls  IMAP, STARTTLS wird mit OK beantwortet (143)
#   imap_starttls_no  STARTTLS wird mit NO abgewiesen
#   imap_plain     IMAP im Klartext, STARTTLS wird nicht angeboten
#   smtps          SMTP, TLS vom ersten Byte an (465)
#   smtp_starttls  SMTP, STARTTLS wird mit 220 beantwortet
#   smtp_starttls_no  STARTTLS wird mit 454 abgewiesen
#   smtps_auth     SMTP mit AUTH PLAIN (#3491)
#   smtps_auth_login  nur AUTH LOGIN, PLAIN wird mit 504 abgewiesen
#   smtp_starttls_auth  STARTTLS; MAIL vor AUTH wird mit 530 abgewiesen
#   imaps_haengt   IMAP, LOGIN bekommt nie eine Schlusszeile
#   stumm          antwortet nie
#
# Aufruf: mail_tls_server_3456.py MODUS PORTDATEI LOGDATEI CERT KEY
# Die TLS-Verschluesselung laeuft ueber MemoryBIO, damit die rohen Bytes des
# Clients mitgeschrieben werden koennen, bevor sie entschluesselt werden.
import base64
import socket
import ssl
import sys
import time

USER = b"user@example.com"
PASS = b"geheim-3456"
MARKER = b"NACHRICHT-3456"
RAW = bytearray()


class Kanal:
    def __init__(self, sock):
        self.sock = sock
        self.rest = bytearray()
        self.inc = None
        self.out = None
        self.obj = None

    def _flush(self):
        d = self.out.read()
        if d:
            self.sock.sendall(d)

    def handshake(self, ctx):
        # Ein Byte, das der Client vor dem Handschlag schon geschickt hat, gehoert in den TLS-Strom.
        self.inc = ssl.MemoryBIO()
        self.out = ssl.MemoryBIO()
        self.obj = ctx.wrap_bio(self.inc, self.out, server_side=True)
        if self.rest:
            self.inc.write(bytes(self.rest))
            self.rest = bytearray()
        while True:
            try:
                self.obj.do_handshake()
                self._flush()
                return True
            except ssl.SSLWantReadError:
                self._flush()
                d = self.sock.recv(65536)
                if not d:
                    return False
                RAW.extend(d)
                self.inc.write(d)
            except ssl.SSLError:
                self._flush()
                return False

    def _fill(self):
        if self.obj is None:
            d = self.sock.recv(65536)
            if not d:
                return False
            RAW.extend(d)
            self.rest += d
            return True
        while True:
            try:
                d = self.obj.read(65536)
                if not d:
                    return False
                self.rest += d
                return True
            except ssl.SSLWantReadError:
                self._flush()
                d = self.sock.recv(65536)
                if not d:
                    return False
                RAW.extend(d)
                self.inc.write(d)
            except (ssl.SSLError, OSError):
                return False

    def linie(self):
        while True:
            i = self.rest.find(b"\n")
            if i >= 0:
                zeile = bytes(self.rest[:i]).rstrip(b"\r")
                del self.rest[:i + 1]
                return zeile
            if not self._fill():
                return None

    def send(self, daten):
        if self.obj is None:
            self.sock.sendall(daten)
        else:
            self.obj.write(daten)
            self._flush()

    def tls_aktiv(self):
        return self.obj is not None


def imap(k, modus, ctx, log):
    if modus.startswith("imaps") and not k.handshake(ctx):
        log("TLS fehler=handshake")
        return
    k.send(b"* OK fake imap ready\r\n")
    while True:
        zeile = k.linie()
        if zeile is None:
            return
        teile = zeile.split(b" ", 2)
        tag = teile[0]
        verb = teile[1].upper() if len(teile) > 1 else b""
        log(f"CMD {verb.decode(errors='replace')} tls={k.tls_aktiv()}")
        if verb == b"CAPABILITY":
            k.send(b"* CAPABILITY IMAP4rev1 STARTTLS\r\n" + tag + b" OK done\r\n")
        elif verb == b"STARTTLS":
            if modus == "imap_starttls_no":
                k.send(tag + b" NO STARTTLS nicht verfuegbar\r\n")
                continue
            if modus != "imap_starttls":
                k.send(tag + b" BAD unbekannt\r\n")
                continue
            k.send(tag + b" OK Begin TLS\r\n")
            if not k.handshake(ctx):
                log("TLS fehler=handshake")
                return
        elif verb == b"LOGIN" and modus == "imaps_haengt":
            k.send(b"* OK still working\r\n")  # nie eine Schlusszeile
        elif verb == b"LOGIN":
            log(f"LOGIN_PASS_SEEN={PASS in zeile} tls={k.tls_aktiv()}")
            k.send(tag + b" OK LOGIN completed\r\n")
        elif verb == b"LOGOUT":
            k.send(b"* BYE bye\r\n" + tag + b" OK\r\n")
            return
        else:
            k.send(tag + b" BAD unbekannt\r\n")


def smtp(k, modus, ctx, log):
    if modus.startswith("smtps") and not k.handshake(ctx):
        log("TLS fehler=handshake")
        return
    k.send(b"220 fake smtp ready\r\n")
    in_daten = False
    angemeldet = modus != "smtp_starttls_auth"
    while True:
        zeile = k.linie()
        if zeile is None:
            return
        if in_daten:
            if zeile == b".":
                in_daten = False
                log("DATA_EMPFANGEN")
                k.send(b"250 OK\r\n")
            continue
        verb = zeile.split(b" ", 1)[0].upper()
        log(f"CMD {verb.decode(errors='replace')} tls={k.tls_aktiv()}")
        if verb == b"AUTH":
            teile = zeile.split(b" ")
            if teile[1] == b"PLAIN" and modus != "smtps_auth_login":
                gut = base64.b64decode(teile[2], validate=True) == b"\0" + USER + b"\0" + PASS
            elif teile[1] == b"LOGIN" and modus == "smtps_auth_login":
                k.send(b"334 VXNlcm5hbWU6\r\n")
                u = base64.b64decode(k.linie(), validate=True)
                k.send(b"334 UGFzc3dvcmQ6\r\n")
                gut = base64.b64decode(k.linie(), validate=True) == PASS and u == USER
            else:
                k.send(b"504 mechanism not supported\r\n")
                continue
            log(f"AUTH {teile[1].decode()} gut={gut}")
            angemeldet = angemeldet or gut
            k.send(b"235 ok\r\n" if gut else b"535 bad credentials\r\n")
        elif verb == b"EHLO":
            # Mehrzeilig und in zwei Segmenten: der Client muss bis zur Schlusszeile lesen.
            k.send(b"250-fake\r\n")
            time.sleep(0.2)
            k.send(b"250 STARTTLS\r\n")
        elif verb == b"STARTTLS":
            if modus == "smtp_starttls_no":
                k.send(b"454 TLS not available\r\n")
                continue
            k.send(b"220 Ready to start TLS\r\n")
            if not k.handshake(ctx):
                log("TLS fehler=handshake")
                return
        elif verb == b"MAIL" and not angemeldet:
            k.send(b"530 authentication required\r\n")
        elif verb == b"DATA":
            in_daten = True
            k.send(b"354 go ahead\r\n")
        elif verb == b"QUIT":
            k.send(b"221 bye\r\n")
            return
        else:
            k.send(b"250 OK\r\n")


def main():
    modus, portdatei, logdatei, cert, key = sys.argv[1:6]
    log_f = open(logdatei, "w")

    def log(text):
        log_f.write(text + "\n")
        log_f.flush()

    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert, key)

    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", 0))
    s.listen(1)
    s.settimeout(30)
    with open(portdatei, "w") as f:
        f.write(str(s.getsockname()[1]))
    try:
        conn, _ = s.accept()
    except socket.timeout:
        log("TIMEOUT")
        log_f.close()
        return
    conn.settimeout(20)
    k = Kanal(conn)
    try:
        if modus == "stumm":  # nimmt an, liest, antwortet nie (auch kein Handschlag)
            conn.settimeout(60)
            while True:
                d = conn.recv(65536)
                if not d:
                    break
                RAW.extend(d)
        elif modus.startswith("smtp"):
            smtp(k, modus, ctx, log)
        else:
            imap(k, modus, ctx, log)
    except (OSError, ssl.SSLError) as e:
        log(f"FEHLER {type(e).__name__}")
    log(f"RAW_BYTES={len(RAW)} PASS_IM_DRAHT={PASS in RAW} MARKER_IM_DRAHT={MARKER in RAW}")
    conn.close()
    s.close()
    log_f.close()


if __name__ == "__main__":
    main()
