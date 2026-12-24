# UDP-Zwischenstation zu tests/quic_transport_4025_test.sh (#4025).
# Aufruf: quic_4025_proxy.py <zielport> <modus>. Meldet "PORT n"; laeuft, bis
# er beendet wird. Modi:
#   verlust  jedes 7. Datagramm je Richtung faellt weg
#   probe    jeder neue Client-Port bekommt eine eigene Server-Seite; nach seinem
#            ersten Datagramm sind 700 ms lang alle weiteren gesperrt
#   vnfalsch auf das erste Datagramm antwortet er selbst mit einer gefaelschten
#            Version Negotiation, die nur Version 2 nennt
#   adresse  sobald ein Initial einen Token traegt, aendert sich die Server-Seite
#   mitschnitt leitet nur weiter (die "lang"-Zeilen zaehlen)
#   rebind   nach einer Pause von 300 ms wechselt einmal die Server-Seite (NAT)
# Meldet je Server-Datagramm mit kurzem Kopf: "srv <pfad> <byte> <dcid>".
import socket, select, sys, time

ZIEL, MODUS = ("127.0.0.1", int(sys.argv[1])), sys.argv[2]


def melde(*a):
    print(*a, flush=True)




def traegt_token(d):
    if d[0] & 0xF0 != 0xC0:          # Initial der Version 1
        return False
    p = 6 + d[5]
    p += 1 + d[p]
    return d[p] != 0


def neu():
    x = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    x.bind(("127.0.0.1", 0))
    return x


vorn = neu()
pfade = [neu()]          # Server-Seiten; Index = Pfadnummer
ports = {}               # Client-Port -> Pfad
melde("PORT", vorn.getsockname()[1])
klient, n = None, [0, 0]
sperre, zuletzt, gewechselt = {}, 0.0, False
while True:
    for s in select.select([vorn] + pfade, [], [], 60)[0]:
        daten, von = s.recvfrom(65535)
        r = 0 if s is vorn else 1
        n[r] += 1
        jetzt = time.monotonic()
        if MODUS == "verlust" and n[r] % 7 == 3:
            melde("verworfen", r)
            continue
        if r == 0:
            klient = von
            if MODUS == "vnfalsch" and not gewechselt:
                gewechselt = True
                dl = daten[5]
                dcid, sl = daten[6:6 + dl], daten[6 + dl]
                scid = daten[7 + dl:7 + dl + sl]
                vorn.sendto(bytes([0xC0, 0, 0, 0, 0, sl]) + scid + bytes([dl]) + dcid
                            + (0x6B3343CF).to_bytes(4, "big"), von)
                melde("vn gefaelscht")
                continue
            if von not in ports:
                if ports and MODUS == "probe":
                    pfade.append(neu())
                    sperre[len(pfade) - 1] = jetzt + 0.7
                    ports[von] = len(pfade) - 1
                    melde("neuer_pfad", ports[von], len(daten))
                    pfade[ports[von]].sendto(daten, ZIEL)
                    continue
                ports[von] = len(pfade) - 1
            if MODUS == "adresse" and len(pfade) == 1 and traegt_token(daten):
                pfade.append(neu())
                ports[von] = len(pfade) - 1
            if MODUS == "rebind" and not gewechselt and zuletzt and jetzt - zuletzt > 0.3:
                gewechselt = True
                pfade.append(neu())
                ports[von] = len(pfade) - 1
                melde("umgebunden", len(daten))
            zuletzt = jetzt
            k = ports[von]
            if jetzt < sperre.get(k, 0):
                continue
            pfade[k].sendto(daten, ZIEL)
        elif klient:
            k = pfade.index(s)
            if daten[0] & 0x80:
                melde("lang", k, len(daten), "%02x" % daten[0])
            else:
                melde("srv", k, len(daten), daten[1:9].hex(), "gesperrt" if jetzt < sperre.get(k, 0) else "")
            zuletzt = jetzt
            ziele = [p for p, i in ports.items() if i == k]
            vorn.sendto(daten, ziele[-1] if ziele else klient)
