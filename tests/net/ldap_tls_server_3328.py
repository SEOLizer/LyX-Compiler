#!/usr/bin/env python3
# Gegenstellen fuer tests/ldap_tls_3328_test.sh (#3328).
#   tls   : TLS-Server mit dem Zertifikat aus CERT/KEY. Nimmt eine Verbindung,
#           liest eine LDAPMessage, protokolliert ob das Passwort im
#           ENTSCHLUESSELTEN Strom steht, antwortet mit BindResponse (Erfolg).
#   plain : Klartext-Listener. Nimmt eine Verbindung, protokolliert die
#           empfangenen Bytes und ob das Passwort darin vorkommt, schliesst.
#   proxy : Relais zwischen Client und TLS-Server (ZIELPORT). Schreibt ALLE
#           Bytes des Drahts mit und protokolliert, ob das Passwort darin
#           im Klartext steht. Das ist der Mitschnitt aus #3328.
# Aufruf: ldap_tls_server_3328.py MODUS PORTDATEI LOGDATEI [CERT KEY | ZIELPORT]
import socket
import ssl
import sys

PASSWORT = b"geheim123"
ANTWORT_BIND_OK = bytes([0x30, 0x0c, 0x02, 0x01, 0x00,
                         0x61, 0x07, 0x0a, 0x01, 0x00, 0x04, 0x00, 0x04, 0x00])
# SearchResultDone (0x65), Ergebnis 0 -- antwortet auf die SearchRequest (#3328).
ANTWORT_SEARCH_DONE = bytes([0x30, 0x0c, 0x02, 0x01, 0x00,
                             0x65, 0x07, 0x0a, 0x01, 0x00, 0x04, 0x00, 0x04, 0x00])


def lies_ldap(verb):
    kopf = verb.recv(2)
    if len(kopf) < 2 or kopf[0] != 0x30:
        return kopf
    laenge = kopf[1]
    daten = b""
    while len(daten) < laenge:
        teil = verb.recv(laenge - len(daten))
        if not teil:
            break
        daten += teil
    return kopf + daten


def relais(s, zielport, log):
    import select
    client, _ = s.accept()
    ziel = socket.create_connection(("127.0.0.1", zielport), timeout=10)
    draht = bytearray()
    offen = [client, ziel]
    while offen:
        bereit, _, _ = select.select(offen, [], [], 10)
        if not bereit:
            break
        for sock in bereit:
            # Ein Gegenueber, das mit RST schliesst (Client schliesst mit ungelesenen Daten), ist hier ein
            # Ende der Verbindung, kein Fehler des Relais: sonst fehlt die WIRE-Zeile und der Test meldet
            # "Mitschnitt" (CI 2026-12-18, ConnectionResetError in recv).
            try:
                daten = sock.recv(65536)
            except (ConnectionResetError, BrokenPipeError):
                daten = b""
            if not daten:
                if sock in offen:
                    offen.remove(sock)
                continue
            draht += daten
            try:
                (ziel if sock is client else client).sendall(daten)
            except (ConnectionResetError, BrokenPipeError):
                if sock in offen:
                    offen.remove(sock)
    log.write(f"WIRE bytes={len(draht)} passwort-im-draht={PASSWORT in draht}\n")
    client.close()
    ziel.close()


def main():
    modus, portdatei, logdatei = sys.argv[1], sys.argv[2], sys.argv[3]
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", 0))
    s.listen(1)
    s.settimeout(20)
    with open(portdatei, "w") as f:
        f.write(str(s.getsockname()[1]))
    log = open(logdatei, "w")
    if modus == "proxy":
        relais(s, int(sys.argv[4]), log)
        log.close()
        s.close()
        return
    try:
        conn, _ = s.accept()
    except socket.timeout:
        log.write("TIMEOUT\n")
        log.close()
        return
    conn.settimeout(10)
    if modus == "tls":
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(sys.argv[4], sys.argv[5])
        try:
            conn = ctx.wrap_socket(conn, server_side=True)
            nachricht = lies_ldap(conn)
            log.write(f"TLS bind-passwort-im-klartext={PASSWORT in nachricht}\n")
            # Nachrichten-ID aus der Anfrage uebernehmen (Byte 4).
            antwort = bytearray(ANTWORT_BIND_OK)
            if len(nachricht) > 4:
                antwort[4] = nachricht[4]
            conn.sendall(bytes(antwort))
            # Zweite Nachricht: Suche (SearchRequest, Anwendung 3 = 0x63).
            such = lies_ldap(conn)
            log.write(f"TLS search-anfrage={len(such) > 5 and such[5] == 0x63}\n")
            antwort = bytearray(ANTWORT_SEARCH_DONE)
            if len(such) > 4:
                antwort[4] = such[4]
            conn.sendall(bytes(antwort))
        except (ssl.SSLError, OSError) as e:
            log.write(f"TLS fehler={type(e).__name__}\n")
    else:
        try:
            daten = conn.recv(4096)
        except OSError:
            daten = b""
        log.write(f"PLAIN bytes={len(daten)} bind-passwort-im-klartext={PASSWORT in daten}\n")
    log.close()
    conn.close()
    s.close()


if __name__ == "__main__":
    main()
