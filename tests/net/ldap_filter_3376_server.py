#!/usr/bin/env python3
# Gegenstelle fuer tests/ldap_filter_3376_test.sh (#3376).
#   filter : liest jede Anfrage STRENG als BER; bei einer Suche muss der Filter
#            ein Filter-CHOICE aus RFC 4511 sein (kein OCTET STRING mit Text).
#            Protokoll: "filter=<kanonischer Text>" oder "FEHLER=<Grund>".
#            Auf "(sn=big)" antwortet sie mit einem Eintrag von 40000 Byte.
#   silent : TLS-Server (CERT/KEY), Handschlag, liest die erste Nachricht,
#            schweigt dann 30 s (Gegenstueck zum Lesetimeout).
# Aufruf: ldap_filter_3376_server.py MODUS PORTDATEI LOGDATEI [CERT KEY]
import socket, ssl, sys, time


def tlv(tag, inhalt):
    n = len(inhalt)
    if n < 128:
        l = bytes([n])
    else:
        b = n.to_bytes((n.bit_length() + 7) // 8, "big")
        l = bytes([128 + len(b)]) + b
    return bytes([tag]) + l + inhalt


def kopf(b, i):
    """(tag, inhalt_start, inhalt_ende) ab b[i]; wirft ValueError bei kaputtem BER."""
    if i + 2 > len(b):
        raise ValueError("abgeschnitten")
    t, l = b[i], b[i + 1]
    i += 2
    if l >= 128:
        k = l - 128
        if k == 0 or i + k > len(b):
            raise ValueError("Laengenfeld")
        l = int.from_bytes(b[i:i + k], "big")
        i += k
    if i + l > len(b):
        raise ValueError("Laenge ueber das Ende")
    return t, i, i + l


def kinder(b, a, e):
    out, i = [], a
    while i < e:
        t, s, f = kopf(b, i)
        out.append((t, s, f))
        i = f
    return out


def esc(v):
    r = ""
    for c in v:
        r += "\\%02x" % c if c in (0, 0x28, 0x29, 0x2a, 0x5c) else chr(c)
    return r


def os_(b, k):
    if k[0] != 0x04:
        raise ValueError("kein OCTET STRING (Tag %02x)" % k[0])
    return b[k[1]:k[2]]


def filt(b, k):
    t, a, e = k
    if t in (0xA0, 0xA1):
        return "(" + ("&" if t == 0xA0 else "|") + "".join(filt(b, c) for c in kinder(b, a, e)) + ")"
    if t == 0xA2:
        ks = kinder(b, a, e)
        if len(ks) != 1:
            raise ValueError("NOT mit %d Kindern" % len(ks))
        return "(!" + filt(b, ks[0]) + ")"
    if t in (0xA3, 0xA5, 0xA6, 0xA8):
        ks = kinder(b, a, e)
        if len(ks) != 2:
            raise ValueError("Vergleich mit %d Teilen" % len(ks))
        op = {0xA3: "=", 0xA5: ">=", 0xA6: "<=", 0xA8: "~="}[t]
        return "(" + os_(b, ks[0]).decode() + op + esc(os_(b, ks[1])) + ")"
    if t == 0x87:
        return "(" + b[a:e].decode() + "=*)"
    if t == 0xA4:
        ks = kinder(b, a, e)
        if len(ks) != 2 or ks[1][0] != 0x30:
            raise ValueError("Substring-Aufbau")
        teile = kinder(b, ks[1][1], ks[1][2])
        if not teile:
            raise ValueError("Substring ohne Teile")
        tags = [x[0] for x in teile]
        if any(x not in (0x80, 0x81, 0x82) for x in tags):
            raise ValueError("Substring-Teil mit falschem Tag")
        if tags.count(0x80) > 1 or tags.count(0x82) > 1 or (0x80 in tags and tags[0] != 0x80) \
           or (0x82 in tags and tags[-1] != 0x82):
            raise ValueError("Substring-Reihenfolge")
        ini = "".join(esc(b[x[1]:x[2]]) for x in teile if x[0] == 0x80)
        fin = "".join(esc(b[x[1]:x[2]]) for x in teile if x[0] == 0x82)
        mitte = "".join(esc(b[x[1]:x[2]]) + "*" for x in teile if x[0] == 0x81)
        s = ini + "*" + mitte + fin
        return "(" + os_(b, ks[0]).decode() + "=" + s + ")"
    raise ValueError("kein Filter-CHOICE (Tag %02x)" % t)


def lies(c):
    h = b""
    while len(h) < 2:
        d = c.recv(2 - len(h))
        if not d:
            return None
        h += d
    l, extra = h[1], b""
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
    return h + extra + body


def done(mid, code):
    return tlv(0x30, mid + tlv(0x65, tlv(0x0A, bytes([code])) + tlv(4, b"") + tlv(4, b"")))


def main():
    modus = sys.argv[1]
    s = socket.socket()
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", 0))
    s.listen(2)
    open(sys.argv[2], "w").write(str(s.getsockname()[1]))
    log = open(sys.argv[3], "w", buffering=1)
    s.settimeout(30)
    c, _ = s.accept()
    c.settimeout(15)
    if modus == "silent":
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(sys.argv[4], sys.argv[5])
        c = ctx.wrap_socket(c, server_side=True)
        m = lies(c)
        log.write("empfangen=%s\n" % (m is not None))
        time.sleep(30)
        return
    while True:
        m = lies(c)
        if m is None:
            break
        t, a, e = kopf(m, 0)
        ks = kinder(m, a, e)
        mid = m[ks[0][1] - 2:ks[0][2]]
        op = m[ks[1][1] - 2]
        if op == 0x60:
            c.sendall(tlv(0x30, mid + tlv(0x61, tlv(0x0A, b"\x00") + tlv(4, b"") + tlv(4, b""))))
        elif op == 0x63:
            try:
                f = kinder(m, ks[1][1], ks[1][2])[6]
                text = filt(m, f)
                log.write("filter=%s\n" % text)
                if text == "(sn=big)":
                    attrs = tlv(0x30, tlv(0x30, tlv(4, b"sn") + tlv(0x31, tlv(4, b"Z" * 40000))))
                    ent = tlv(0x30, mid + tlv(0x64, tlv(4, b"cn=x,dc=y") + attrs))
                    c.sendall(ent)
                c.sendall(done(mid, 0))
            except (ValueError, IndexError) as ex:
                log.write("FEHLER=%s\n" % ex)
                c.sendall(done(mid, 2))
        elif op == 0x42:
            break
    log.write("ende\n")


main()
