# aioquic-Gegenstelle zu tests/quic_transport_4025_test.sh (#4025).
# Aufruf: quic_4025_peer.py <verzeichnis> <port> <modus>
import asyncio, os, sys

from aioquic.asyncio import connect
from aioquic.quic.configuration import QuicConfiguration

V1, V2 = 1, 0x6B3343CF

DIR, PORT, MODUS = sys.argv[1], int(sys.argv[2]), sys.argv[3]


def melde(*a):
    print(*a, flush=True)


def klient(**kw):
    cfg = QuicConfiguration(is_client=True, server_name="localhost",
                            alpn_protocols=["hq-interop"], **kw)
    cfg.load_verify_locations(os.path.join(DIR, "ca.pem"))
    return cfg


def daten(k, n=100000):
    return bytes((i * (11 + 2 * k)) & 255 for i in range(n))


async def echo(c, inhalt):
    reader, writer = await c.create_stream()
    writer.write(inhalt)
    writer.write_eof()
    return await asyncio.wait_for(reader.read(), 25) == inhalt


async def mehrfach():
    offen = asyncio.Semaphore(0)

    async def eine(k):
        async with connect("127.0.0.1", PORT, configuration=klient()) as c:
            melde("verbunden", k)
            melde("echo", k, int(await echo(c, daten(k))))

    await asyncio.gather(*(eine(k) for k in range(3)))


async def cids():
    async with connect("127.0.0.1", PORT, configuration=klient()) as c:
        await c.wait_connected()
        melde("echo", int(await echo(c, daten(0))))
        q = c._quic
        melde("vorrat", len(q._peer_cid_available))
        # Mehr Wechsel als Vorrat: jede zurueckgegebene ID muss ersetzt werden.
        gesehen = {q._peer_cid.cid}
        for k in range(8):
            c.change_connection_id()
            gesehen.add(q._peer_cid.cid)
            await asyncio.wait_for(c.ping(), 10)      # Antwort ueber die neue ID
        melde("verschieden", len(gesehen))
        melde("vorrat_danach", len(q._peer_cid_available))
        melde("echo_danach", int(await echo(c, daten(1))))


async def stroeme():
    # 40 nacheinander und je 4 gleichzeitig: weit ueber die Anfangsgrenze 4.
    async with connect("127.0.0.1", PORT, configuration=klient()) as c:
        gut = 0
        for k in range(10):
            erg = await asyncio.gather(*(echo(c, daten(4 * k + j, 5000)) for j in range(4)))
            gut += sum(erg)
        melde("stroeme_gut", gut)


async def abbruch():
    # STOP_SENDING: der Server antwortet mit RESET_STREAM, der Platz wird frei.
    from aioquic.quic.events import StreamReset
    from aioquic.asyncio.protocol import QuicConnectionProtocol
    resets = []

    class P(QuicConnectionProtocol):
        def quic_event_received(self, ev):
            if isinstance(ev, StreamReset):
                resets.append(ev.stream_id)
            super().quic_event_received(ev)

    async with connect("127.0.0.1", PORT, configuration=klient(), create_protocol=P) as c:
        for k in range(12):
            reader, writer = await c.create_stream()
            sid = writer.get_extra_info("stream_id")
            writer.write(daten(k, 5000))
            c._quic.stop_stream(sid, 7)
            writer.write_eof()
            c.transmit()
            for _ in range(200):
                if sid in resets:
                    break
                await asyncio.sleep(0.02)
        melde("resets", len(resets))
        melde("echo_danach", int(await echo(c, daten(1))))


def melde_version(c):
    melde("version", c._quic._version)


async def vclient(**kw):
    async with connect("127.0.0.1", PORT, configuration=klient(**kw)) as c:
        await c.wait_connected()
        melde("echo", int(await echo(c, daten(0))))
        melde_version(c)
        # aioquic 1.3.0 erneuert auch in Version 2 mit "quic ku" statt "quicv2 ku"
        # (RFC 9369 3.3.2) -- die Erneuerung wird nur in Version 1 verlangt.
        if c._quic._version == V1:
            c.request_key_update()
        melde("zweites", int(await echo(c, daten(1))))


async def v1():
    await vclient(original_version=V1, supported_versions=[V2, V1])


async def v2():
    await vclient(original_version=V2, supported_versions=[V2])


async def server():
    # aioquic als Server: echoe jeden Strom, melde die Version.
    from aioquic.asyncio import serve
    cfg = QuicConfiguration(is_client=False, alpn_protocols=["hq-interop"])
    cfg.load_cert_chain(os.path.join(DIR, "leaf.pem"), os.path.join(DIR, "leafkey.pem"))
    offen = []

    def strom(reader, writer):
        async def lauf():
            d = await reader.read()
            melde("version", writer.transport.protocol._quic._version)
            writer.write(d)
            writer.write_eof()
        offen.append(asyncio.ensure_future(lauf()))

    await serve("127.0.0.1", PORT, configuration=cfg, stream_handler=strom)
    melde("bereit")
    await asyncio.sleep(30)


async def vnroh():
    # Unbekannte Version: die Antwort muss eine Version Negotiation sein.
    import socket
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(3)
    dcid, scid = bytes(range(1, 13)), bytes(range(21, 27))
    kopf = bytes([0xC0]) + (0x5A5A5A5A).to_bytes(4, "big") + bytes([12]) + dcid + bytes([6]) + scid
    s.sendto(kopf + bytes(1200 - len(kopf)), ("127.0.0.1", PORT))
    a = s.recv(2048)
    melde("vn", int(a[0] >> 7), int.from_bytes(a[1:5], "big"), a[5:12] == bytes([6]) + scid,
          a[12:25] == bytes([12]) + dcid)
    melde("liste", [hex(int.from_bytes(a[i:i + 4], "big")) for i in range(25, len(a), 4)])
    s.settimeout(1)
    s.sendto(kopf + bytes(900), ("127.0.0.1", PORT))
    try:
        s.recv(2048)
        melde("klein beantwortet")
    except socket.timeout:
        melde("klein verworfen")


async def cids_einmal():
    async with connect("127.0.0.1", PORT, configuration=klient()) as c:
        melde("echo", int(await echo(c, daten(0))))


async def frueh():
    # Erst voller Handschlag (Ticket), dann 0-RTT mit diesem Ticket, dann
    # dasselbe Ticket noch einmal.
    tickets = []
    async with connect("127.0.0.1", PORT, configuration=klient(),
                       session_ticket_handler=tickets.append) as c:
        melde("echo1", int(await echo(c, daten(0, 5000))))
        await asyncio.sleep(0.3)
    melde("tickets", len(tickets), tickets[0].max_early_data_size if tickets else 0)
    for k in (2, 3):
        cfg = klient()
        cfg.session_ticket = tickets[0]
        async with connect("127.0.0.1", PORT, configuration=cfg, wait_connected=False) as c:
            reader, writer = await c.create_stream()
            writer.write(daten(0, 5000))
            writer.write_eof()
            r = await asyncio.wait_for(reader.read(), 15)
            melde("echo%d" % k, int(r == daten(0, 5000)))
            melde("angenommen%d" % k, int(c._quic.tls.early_data_accepted))


async def fruehv2():
    # Ticket aus Version 1: in Version 2 darf der Server es nicht annehmen
    # (RFC 9369 6), in Version 1 schon (Gegenprobe).
    tickets = []
    async with connect("127.0.0.1", PORT, configuration=klient(),
                       session_ticket_handler=tickets.append) as c:
        melde("echo1", int(await echo(c, daten(0, 5000))))
        await asyncio.sleep(0.3)
    for k, v in ((2, V2), (3, V1)):
        cfg = klient(original_version=v, supported_versions=[v])
        cfg.session_ticket = tickets[0]
        async with connect("127.0.0.1", PORT, configuration=cfg) as c:
            melde("echo%d" % k, int(await echo(c, daten(0, 5000))))
            melde("wieder%d" % k, int(c._quic.tls.session_resumed))


async def main():
    try:
        async with asyncio.timeout(40):
            await globals()[MODUS]()
    except (ConnectionError, TimeoutError, asyncio.TimeoutError) as e:
        melde("abbruch", type(e).__name__)
    melde("fertig")
    os._exit(0)


asyncio.run(main())
