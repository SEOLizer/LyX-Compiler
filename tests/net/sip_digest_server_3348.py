#!/usr/bin/env python3
# Mock-SIP-Server fuer tests/sip_digest_3348_test.sh (#3348).
#
# Unabhaengige Gegenrechnung: die Digest-Antwort wird hier mit hashlib
# berechnet, nicht mit der Lyx-Funktion. Ablauf je Anfrage:
#   REGISTER ohne Authorization  -> 401 mit WWW-Authenticate (RFC 2617)
#   REGISTER mit Authorization   -> 200, wenn die Antwort stimmt, sonst 403
#   MESSAGE                      -> 200, Absender wird protokolliert
# Varianten (4. Argument), jeweils nur eine Anfrage: sha256 (algorithm=SHA-256),
# authint (qop="auth-int"). Der Client muss beide laut abweisen (-5, -6).
# Aufruf: sip_digest_server_3348.py PORTDATEI LOGDATEI [md5|sha256|authint]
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
    anfragen = ANFRAGEN if variante == "md5" else 1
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
                alg = "SHA-256" if variante == "sha256" else "MD5"
                qop = "auth-int" if variante == "authint" else "auth"
                zus = (f'WWW-Authenticate: Digest realm="{REALM}", nonce="{NONCE}", '
                       f'opaque="{OPAQUE}", qop="{qop}", algorithm={alg}')
                s.sendto(antwort("401 Unauthorized", text, zus), addr)
                log.write("REG-challenge\n")
            else:
                felder = dict(re.findall(r'(\w+)="([^"]*)"', auth))
                felder.update(dict(re.findall(r'(\w+)=([^",\s]+)', auth)))
                log.write(f"REG-cnonce {felder.get('cnonce')}\n")
                ha1 = md5(f"{USER}:{REALM}:{PASS}")
                ha2 = md5(f"REGISTER:{felder['uri']}")
                erwartet = md5(f"{ha1}:{NONCE}:{felder['nc']}:{felder['cnonce']}:auth:{ha2}")
                if felder.get("response") == erwartet and felder.get("username") == USER:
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
