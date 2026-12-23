# aioquic-Client gegen den Lyx-QUIC-Server (#3891).
# Aufruf: quic_srv_3891_client.py <port> <ca.pem> <modus>
# Modi: gut | verlust (jedes 5. Datagramm weg) | umbinden (Proxy wechselt
# mitten in der Verbindung den Quellport) | download (kleine Anfrage, 300000
# Byte Antwort; der Port wechselt unter einem reinen ACK) | alpn (falsches ALPN) | stumm (nur
# das erste Datagramm kommt an: 3x-Grenze messen)
import asyncio, os, sys

# StreamWriter.__del__ (Python 3.14) schreibt auf dem fremden uni-Stream -- festhalten.
FEST = []

from aioquic.asyncio import connect
from aioquic.quic.configuration import QuicConfiguration

PORT, CA, MODUS = int(sys.argv[1]), sys.argv[2], sys.argv[3]


def melde(*a):
    print(*a, flush=True)


class Proxy(asyncio.DatagramProtocol):
    def __init__(self):
        self.auf, self.klient, self.n = None, None, [0, 0]
        self.byte = [0, 0]
        self.gewechselt = False

    def connection_made(self, t):
        self.t = t

    def weiter(self, richtung, data):
        self.n[richtung] += 1
        self.byte[richtung] += len(data)
        if MODUS == "verlust" and self.n[richtung] % 5 == 2:
            melde("verworfen", richtung)
            return False
        if MODUS == "stumm" and richtung == 0 and self.n[0] > 1:
            return False
        return True

    def datagram_received(self, data, addr):
        self.klient = addr
        if not self.weiter(0, data):
            return
        if ((MODUS == "umbinden" and self.n[0] == 30)
                or (MODUS == "download" and self.byte[1] > 40000 and len(data) < 100
                    and not data[0] & 0x80 and not self.gewechselt)):
            self.gewechselt = True
            asyncio.ensure_future(self.umbinden(data))
            return
        self.auf.sendto(data)

    async def umbinden(self, data):
        alt = self.auf
        self.auf, _ = await asyncio.get_running_loop().create_datagram_endpoint(
            lambda: Rueck(self), remote_addr=("127.0.0.1", PORT))
        melde("umgebunden", self.auf.get_extra_info("sockname")[1], len(data))
        alt.close()
        self.auf.sendto(data)


class Rueck(asyncio.DatagramProtocol):
    def __init__(self, vorn):
        self.vorn = vorn

    def datagram_received(self, data, addr):
        if self.vorn.weiter(1, data):
            self.vorn.t.sendto(data, self.vorn.klient)


async def lies(reader):
    return await asyncio.wait_for(reader.read(), 25)


async def main():
    loop = asyncio.get_running_loop()
    ziel = PORT
    vorn = Proxy()
    t, _ = await loop.create_datagram_endpoint(lambda: vorn, local_addr=("127.0.0.1", 0))
    vorn.auf, _ = await loop.create_datagram_endpoint(lambda: Rueck(vorn), remote_addr=("127.0.0.1", PORT))
    ziel = t.get_extra_info("sockname")[1]

    cfg = QuicConfiguration(is_client=True, server_name="localhost",
                            alpn_protocols=["falsch" if MODUS == "alpn" else "hq-interop"])
    cfg.load_verify_locations(CA)
    eingehend = asyncio.Queue()

    def neu(reader, writer):
        eingehend.put_nowait((reader, writer))

    try:
        async with asyncio.timeout(3 if MODUS == "stumm" else 40):
            async with connect("127.0.0.1", ziel, configuration=cfg, stream_handler=neu) as c:
                reader, writer = await c.create_stream()
                if MODUS == "download":
                    writer.write(b"GIB")
                    writer.write_eof()
                    antwort = await asyncio.wait_for(reader.read(), 15)
                    melde("download", len(antwort), int(antwort == bytes((i * 13) & 255 for i in range(300000))))
                    melde("fertig")
                    c.close()
                    await asyncio.sleep(0.5)
                    os._exit(0)
                daten = bytes((i * 11) & 255 for i in range(200000))
                writer.write(daten)
                writer.write_eof()
                echo = await lies(reader)
                melde("echo", len(echo), int(echo == daten))
                _, u = await c.create_stream(is_unidirectional=True)
                u.write(b"uni vom client " * 20)
                u.write_eof()
                r, _w = await asyncio.wait_for(eingehend.get(), 10)
                FEST.append(_w)
                zurueck = await lies(r)
                melde("uni", _w.get_extra_info("stream_id"), int(zurueck == b"uni vom client " * 20))
    except (ConnectionError, TimeoutError, asyncio.TimeoutError) as e:
        melde("abbruch", type(e).__name__)
    if MODUS == "stumm":
        await asyncio.sleep(2)
        melde("byte", vorn.byte[0], vorn.byte[1])
    melde("fertig")
    os._exit(0)


asyncio.run(main())
