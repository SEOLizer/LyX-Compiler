# UDP-Zwischenstation zu tests/quic_transport_4025_test.sh (#4025).
# Aufruf: quic_4025_proxy.py <zielport> <modus>. Meldet "PORT n"; laeuft, bis
# er beendet wird. Modi: verlust (jedes 7. Datagramm je Richtung faellt weg).
import socket, select, sys

ZIEL, MODUS = ("127.0.0.1", int(sys.argv[1])), sys.argv[2]


def melde(*a):
    print(*a, flush=True)


vorn = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
vorn.bind(("127.0.0.1", 0))
hinten = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
hinten.bind(("127.0.0.1", 0))
melde("PORT", vorn.getsockname()[1])
klient, n = None, [0, 0]
while True:
    for s in select.select([vorn, hinten], [], [], 60)[0]:
        daten, von = s.recvfrom(65535)
        r = 0 if s is vorn else 1
        if r == 0:
            klient = von
        n[r] += 1
        if MODUS == "verlust" and n[r] % 7 == 3:
            melde("verworfen", r)
            continue
        if r == 0:
            hinten.sendto(daten, ZIEL)
        elif klient:
            vorn.sendto(daten, klient)
