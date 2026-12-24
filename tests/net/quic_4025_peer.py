# aioquic-Gegenstelle zu tests/quic_transport_4025_test.sh (#4025).
# Aufruf: quic_4025_peer.py <verzeichnis> <port> <modus>
import asyncio, os, sys

from aioquic.asyncio import connect
from aioquic.quic.configuration import QuicConfiguration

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


async def main():
    try:
        async with asyncio.timeout(40):
            await globals()[MODUS]()
    except (ConnectionError, TimeoutError, asyncio.TimeoutError) as e:
        melde("abbruch", type(e).__name__)
    melde("fertig")
    os._exit(0)


asyncio.run(main())
