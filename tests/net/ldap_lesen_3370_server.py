#!/usr/bin/env python3
# Gegenstelle fuer tests/ldap_lesen_3370_test.sh (#3370): ein LDAP-Server, der
#  - jede Anfrage STRENG als BER liest (Laengen muessen aufgehen, kein Rest),
#  - die Antwort in kleinen Stuecken mit Pausen schickt (Kopf mitten geteilt,
#    Suchantwort > 8192 Byte, Done-Nachricht erst danach).
# Aufruf: ldap_lesen_3370_server.py PORTDATEI LOGDATEI
import socket, sys, time


def tlv(tag, inhalt):
    n = len(inhalt)
    if n < 128:
        l = bytes([n])
    else:
        b = n.to_bytes((n.bit_length() + 7) // 8, "big")
        l = bytes([128 + len(b)]) + b
    return bytes([tag]) + l + inhalt


def ber_ok(b):
    """True, wenn b genau aus wohlgeformten TLVs besteht (Laengen gehen auf)."""
    i = 0
    while i < len(b):
        if i + 2 > len(b):
            return False
        t, l = b[i], b[i + 1]
        i += 2
        if l >= 128:
            k = l - 128
            if k == 0 or i + k > len(b):
                return False
            l = int.from_bytes(b[i:i + k], "big")
            i += k
        if i + l > len(b):
            return False
        if t & 0x20 and not ber_ok(b[i:i + l]):
            return False
        i += l
    return i == len(b)


def lies(c):
    kopf = b""
    while len(kopf) < 2:
        d = c.recv(2 - len(kopf))
        if not d:
            return None
        kopf += d
    l, extra = kopf[1], b""
    if l >= 128:
        k = l - 128
        while len(extra) < k:
            extra += c.recv(k - len(extra))
        l = int.from_bytes(extra, "big")
    body = b""
    while len(body) < l:
        d = c.recv(l - len(body))
        if not d:
            break
        body += d
    return kopf + extra + body


def stuecke(c, daten, n, pause):
    for i in range(0, len(daten), n):
        c.sendall(daten[i:i + n])
        time.sleep(pause)


s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", 0))
s.listen(2)
open(sys.argv[1], "w").write(str(s.getsockname()[1]))
log = open(sys.argv[2], "w", buffering=1)
s.settimeout(30)
c, _ = s.accept()
c.settimeout(10)
for _ in range(3):
    m = lies(c)
    if m is None:
        break
    inner = m[2 + (m[1] - 128 if m[1] >= 128 else 0):]   # hinter dem SEQUENCE-Kopf: ab messageID
    op = inner[2 + inner[1]]
    mid = inner[:2 + inner[1]]
    log.write("op=%02x len=%d gueltig=%s\n" % (op, len(m), ber_ok(m)))
    if op == 0x60:
        ant = tlv(0x30, mid + tlv(0x61, tlv(0x0A, b"\x00") + tlv(4, b"") + tlv(4, b"")))
        stuecke(c, ant, 7, 0.1)                 # Kopf und Rumpf in 7-Byte-Stuecken
    elif op == 0x63:
        gross = b"Z" * 9000
        attrs = tlv(0x30, tlv(0x30, tlv(4, b"mail") + tlv(0x31, tlv(4, b"a@b.example"))) +
                          tlv(0x30, tlv(4, b"gross") + tlv(0x31, tlv(4, gross))))
        eintrag = tlv(0x30, mid + tlv(0x64, tlv(4, b"cn=x,dc=y") + attrs))
        fertig = tlv(0x30, mid + tlv(0x65, tlv(0x0A, b"\x00") + tlv(4, b"") + tlv(4, b"")))
        stuecke(c, eintrag, 1500, 0.05)
        c.sendall(fertig)
    elif op == 0x42:
        break
log.write("ende\n")
c.close()
