#!/usr/bin/env python3
# Mock-SIP-Server fuer tests/sip_digest_3348_test.sh (#3348).
#
# Unabhaengige Gegenrechnung: die Digest-Antwort wird hier mit hashlib
# berechnet, nicht mit der Lyx-Funktion. Ablauf je Anfrage:
#   REGISTER ohne Authorization  -> 401 mit WWW-Authenticate (RFC 2617)
#   REGISTER mit Authorization   -> 200, wenn die Antwort stimmt, sonst 403
#   MESSAGE                      -> 200, Absender wird protokolliert
# Varianten (4. Argument): md5 (Standard, fuenf Anfragen), sha256 (RFC 7616),
# authint (qop=auth-int mit MD5), sha256ai (SHA-256 und auth-int): je zwei
# Anfragen, der Server rechnet die erwartete Antwort selbst nach (#3370).
# sha512 (algorithm=SHA-512-256) und qopx (qop="foo") werden vom Client laut
# abgewiesen (-5, -6), je eine Anfrage.
# Aufruf: sip_digest_server_3348.py PORTDATEI LOGDATEI [md5|sha256|authint|sha256ai|sha512|qopx]
# Die Datei PORTDATEI erhaelt den gebundenen Port. Das Passwort ist fest
# "Circle Of Life" (RFC 2617 §3.5, Benutzer Mufasa).

import hashlib
import re
import socket
import sys
import time

PASS = "Circle Of Life"
USER = "Mufasa"
REALM = "testrealm@host.com"
NONCE = "dcd98b7102dd2f0e8b11d0f600bfb0c093"
OPAQUE = "5ccc069c403ebaf9f0171e9517f40e41"
ANFRAGEN = 5


def md5(s):
    return hashlib.md5(s.encode()).hexdigest()


def sha256(s):
    return hashlib.sha256(s.encode()).hexdigest()


# Variante -> (Algorithmus, qop, Anfragen)
VARIANTEN = {"md5": ("MD5", "auth", 5), "sha256": ("SHA-256", "auth", 2),
             "authint": ("MD5", "auth-int", 2), "sha256ai": ("SHA-256", "auth-int", 2),
             "sha512": ("SHA-512-256", "auth", 1), "qopx": ("MD5", "foo", 1)}


def kopf(text, name):
    for zeile in text.split("\r\n"):
        if zeile.lower().startswith(name.lower() + ":"):
            return zeile.split(":", 1)[1].strip()
    return None


def antwort(status, anfrage, zusatz=""):
    zeilen = [f"SIP/2.0 {status}"]
    for n in ("Via", "From", "To", "Call-ID", "CSeq"):
        v = kopf(anfrage, n)
        if v is not None:
            zeilen.append(f"{n}: {v}")
    zeilen.append("Content-Length: 0")
    if zusatz:
        zeilen.append(zusatz)
    return ("\r\n".join(zeilen) + "\r\n\r\n").encode()


def main():
    portdatei, logdatei = sys.argv[1], sys.argv[2]
    variante = sys.argv[3] if len(sys.argv) > 3 else "md5"
    alg, qop, anfragen = VARIANTEN[variante]
    H = sha256 if alg == "SHA-256" else md5
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    s.settimeout(20)
    with open(portdatei, "w") as f:
        f.write(str(s.getsockname()[1]))
    log = open(logdatei, "w")
    for _ in range(anfragen):
        try:
            daten, addr = s.recvfrom(8192)
        except socket.timeout:
            log.write("TIMEOUT\n")
            break
        text = daten.decode("latin-1")
        methode = text.split(" ", 1)[0]
        if methode == "REGISTER":
            via = kopf(text, "Via") or ""
            m_br = re.search(r"branch=([^;\s]+)", via)
            log.write(f"REG-branch {m_br.group(1) if m_br else '?'}\n")
            auth = kopf(text, "Authorization")
            if auth is None:
                zus = (f'WWW-Authenticate: Digest realm="{REALM}", nonce="{NONCE}", '
                       f'opaque="{OPAQUE}", qop="{qop}", algorithm={alg}')
                s.sendto(antwort("401 Unauthorized", text, zus), addr)
                log.write("REG-challenge\n")
            else:
                felder = dict(re.findall(r'(\w+)="([^"]*)"', auth))
                felder.update(dict(re.findall(r'(\w+)=([^",\s]+)', auth)))
                log.write(f"REG-cnonce {felder.get('cnonce')}\n")
                ha1 = H(f"{USER}:{REALM}:{PASS}")
                a2 = f"REGISTER:{felder['uri']}"
                if qop == "auth-int":
                    a2 += ":" + H("")
                ha2 = H(a2)
                erwartet = H(f"{ha1}:{NONCE}:{felder['nc']}:{felder['cnonce']}:{qop}:{ha2}")
                log.write(f"REG-alg {felder.get('algorithm')} qop {felder.get('qop')}\n")
                if (felder.get("response") == erwartet and felder.get("username") == USER
                        and felder.get("algorithm") == alg and felder.get("qop") == qop):
                    s.sendto(antwort("200 OK", text), addr)
                    log.write("REG-ok\n")
                else:
                    s.sendto(antwort("403 Forbidden", text), addr)
                    log.write("REG-bad\n")
        elif methode == "MESSAGE":

            from_ = kopf(text, "From") or ""
            m = re.search(r"sip:([^@>]+)@", from_)
            log.write(f"MSG from={m.group(1) if m else '?'}\n")
            s.sendto(antwort("200 OK", text), addr)
        else:
            log.write(f"ANDERS {methode}\n")
        log.flush()
    log.close()
    s.close()


if __name__ == "__main__":
    main()
