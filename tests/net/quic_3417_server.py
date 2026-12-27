# Gegenstelle fuer tests/quic_3417_test.sh (#3417): aioquic-Echo-Server.
# Aufruf: quic_3417_server.py <verzeichnis> <modus>
# Schreibt ca.der/fremd.der nach <verzeichnis>, meldet "PORT n" und je Ereignis
# eine Zeile. Modus: any | aes128 | aes256 | chacha | verlust | korrupt | falschid | kein0rtt
# | retry | retrykaputt (#3826: Retry-Paket, bei "kaputt" mit verfaelschtem
# Integritaetstag) | tp:<feld>=<wert> (#3826: Transportparameter-Feld ueberschreiben, z.B. tp:ack_delay_exponent=21)
import asyncio, datetime, random, sys

from aioquic.asyncio import QuicConnectionProtocol, serve
from aioquic.quic import events
from aioquic.quic.configuration import QuicConfiguration
from aioquic.quic.connection import QuicConnection
from aioquic.tls import CipherSuite
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import NameOID

VERZ, MODUS = sys.argv[1], sys.argv[2]


def melde(*a):
    print(*a, flush=True)


def zertifikat(cn, schluessel, aussteller=None, aussteller_key=None, ca=False):
    name = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, cn)])
    jetzt = datetime.datetime.now(datetime.timezone.utc)
    b = (x509.CertificateBuilder().subject_name(name)
         .issuer_name(aussteller.subject if aussteller else name)
         .public_key(schluessel.public_key()).serial_number(x509.random_serial_number())
         .not_valid_before(jetzt - datetime.timedelta(days=1))
         .not_valid_after(jetzt + datetime.timedelta(days=30))
         .add_extension(x509.BasicConstraints(ca=ca, path_length=None), critical=True))
    if not ca:
        b = b.add_extension(x509.SubjectAlternativeName([x509.DNSName("localhost")]), critical=False)
    return b.sign(aussteller_key or schluessel, hashes.SHA256())


ca_key = ec.generate_private_key(ec.SECP256R1())
ca = zertifikat("quic-test-ca", ca_key, ca=True)
leaf_key = ec.generate_private_key(ec.SECP256R1())
leaf = zertifikat("localhost", leaf_key, ca, ca_key)
fremd = zertifikat("fremde-ca", ec.generate_private_key(ec.SECP256R1()), ca=True)
for datei, zert in (("ca.der", ca), ("fremd.der", fremd)):
    with open(f"{VERZ}/{datei}", "wb") as f:
        f.write(zert.public_bytes(serialization.Encoding.DER))

if MODUS == "falschid":
    # Transportparameter mit falscher original_destination_connection_id.
    echt = QuicConnection._serialize_transport_parameters

    def falsch(self):
        self._original_destination_connection_id = bytes(8)
        return echt(self)

    QuicConnection._serialize_transport_parameters = falsch


if MODUS.startswith("tp:"):
    # #3826: ein Transportparameter-Feld ueberschreiben (Wertebereichs-Pruefung
    # des Clients). Greift unmittelbar vor dem Serialisieren.
    import aioquic.quic.connection as _c
    _feld, _wert = MODUS[3:].split("=")
    _echt_push = _c.push_quic_transport_parameters

    def _push(buf, params):
        setattr(params, _feld, int(_wert))
        return _echt_push(buf, params)

    _c.push_quic_transport_parameters = _push


if MODUS == "retrykaputt":
    # Retry-Paket mit verfaelschtem Integritaetstag (letztes Byte gekippt).
    import aioquic.asyncio.server as _srv
    _echt_retry = _srv.encode_quic_retry

    def _kaputt(*a, **k):
        b = bytearray(_echt_retry(*a, **k))
        b[-1] ^= 1
        melde("retry verfaelscht gesendet")
        return bytes(b)

    _srv.encode_quic_retry = _kaputt


class Echo(QuicConnectionProtocol):
    def quic_event_received(self, ev):
        if isinstance(ev, events.HandshakeCompleted):
            if MODUS == "uni":
                # #4128: die Bestaetigung kommt sicher NACH den Daten -- so
                # entsteht die CI-Reihenfolge jedes Mal statt nur unter Last.
                self._quic._ack_delay = 0.05
            melde("handshake alpn", ev.alpn_protocol, "resumed", int(ev.session_resumed),
                  "early", int(ev.early_data_accepted),
                  "suite", hex(int(self._quic.tls.key_schedule.cipher_suite)),
                  "retry", int(self._quic._retry_source_connection_id is not None))
        elif isinstance(ev, events.StreamDataReceived) and MODUS == "uni":
            self.puffer = getattr(self, "puffer", {})
            b = self.puffer.setdefault(ev.stream_id, bytearray())
            b.extend(ev.data)
            if not ev.end_stream:
                return
            melde("strom", ev.stream_id, "len", len(b))
            if ev.stream_id == 2:
                self.erst = bytes(b)
                u = self._quic.get_next_available_stream_id(is_unidirectional=True)
                self._quic.send_stream_data(u, self.erst, True)
                d = self._quic.get_next_available_stream_id()
                self._quic.send_stream_data(d, b"hallo vom Server", False)
                self._quic.send_stream_data(d, b"", True)
                self.transmit()
            elif ev.stream_id == 1:
                melde("antwort", bytes(b) == b"hallo vom Server")
        elif isinstance(ev, events.StreamDataReceived) and MODUS == "stau":
            self.laenge = getattr(self, "laenge", 0) + len(ev.data)
            if ev.end_stream:
                melde("stau empfangen", self.laenge)
                self._quic.send_stream_data(ev.stream_id, b"ok", True)
                self.transmit()
        elif isinstance(ev, events.StreamDataReceived):
            pfad = self._quic._network_paths[0]
            if pfad.addr != getattr(self, "pfad", None):
                self.pfad = pfad.addr
                melde("pfad", pfad.addr[1], "cid", self._quic.host_cid.hex())
            daten = ev.data
            if daten.startswith(b"SERVER-KU"):
                self._quic.request_key_update()
                melde("keyupdate vom Server")
            self._quic.send_stream_data(ev.stream_id, daten, ev.end_stream)
            self.transmit()
        elif isinstance(ev, events.ConnectionTerminated):
            melde("ende", hex(ev.error_code))


class Verlust(asyncio.DatagramProtocol):
    """Reicht Datagramme weiter; verwirft ("verlust") bzw. verfaelscht
    ("korrupt") in beide Richtungen jedes fuenfte."""

    def __init__(self, ziel):
        self.ziel, self.auf, self.klient, self.n = ziel, None, None, [0, 0]

    def connection_made(self, t):
        self.t = t

    def _weiter(self, richtung, data):
        self.n[richtung] += 1
        if self.n[richtung] % 5 != 2:
            return data
        if MODUS == "korrupt":
            melde("verfaelscht", richtung)
            i = random.randrange(len(data) // 2, len(data))
            return data[:i] + bytes([data[i] ^ 0x40]) + data[i + 1:]
        melde("verworfen", richtung)
        return None

    def datagram_received(self, data, addr):
        self.klient = addr
        data = self._weiter(0, data)
        if data:
            self.auf.sendto(data)


class Sperre(asyncio.DatagramProtocol):
    """Reicht nur die erste Quelladresse durch: ein neuer Pfad bleibt stumm."""

    def __init__(self):
        self.auf, self.klient = None, None

    def connection_made(self, t):
        self.t = t

    def datagram_received(self, data, addr):
        if self.klient is None:
            self.klient = addr
        if addr != self.klient:
            melde("gesperrt", addr[1], len(data))
            return
        self.auf.sendto(data)


class SperrRueck(asyncio.DatagramProtocol):
    def __init__(self, vorn):
        self.vorn = vorn

    def datagram_received(self, data, addr):
        self.vorn.t.sendto(data, self.vorn.klient)


class Stau(asyncio.DatagramProtocol):
    """Umlaufzeit 200 ms (nur der Rueckweg wartet). Zaehlt die Byte des Clients
    je Schub und verwirft genau das 36. grosse Datagramm. Ein Schub ist alles
    innerhalb eines Umlaufs ab seinem ersten Datagramm (Fenster 190 ms) -- eine
    Pausenerkennung sieht mit Pacing (RFC 9002 7.7) keine Grenzen mehr."""

    def __init__(self):
        self.auf, self.klient = None, None
        self.beginn, self.schub, self.n = None, 0, 0

    def connection_made(self, t):
        self.t = t

    def datagram_received(self, data, addr):
        self.klient = addr
        jetzt = asyncio.get_running_loop().time()
        if len(data) > 1000 and not data[0] & 0x80:
            if self.beginn is None:
                self.beginn = jetzt
            elif jetzt - self.beginn >= 0.19:
                melde("schub", self.schub)
                self.schub, self.beginn = 0, jetzt
            self.schub += len(data)
            self.n += 1
            if self.n == 36:
                melde("verworfen nach schub", self.schub)
                return
        self.auf.sendto(data)


class StauRueck(asyncio.DatagramProtocol):
    def __init__(self, vorn):
        self.vorn = vorn

    def datagram_received(self, data, addr):
        asyncio.get_running_loop().call_later(0.2, self.vorn.t.sendto, data, self.vorn.klient)


class Rueck(asyncio.DatagramProtocol):
    def __init__(self, vorn):
        self.vorn = vorn

    def datagram_received(self, data, addr):
        data = self.vorn._weiter(1, data)
        if data:
            self.vorn.t.sendto(data, self.vorn.klient)


async def main():
    suiten = {"aes128": [CipherSuite.AES_128_GCM_SHA256],
              "aes256": [CipherSuite.AES_256_GCM_SHA384],
              "chacha": [CipherSuite.CHACHA20_POLY1305_SHA256]}
    cfg = QuicConfiguration(is_client=False, alpn_protocols=["hq-interop"],
                            max_data=1 << 22 if MODUS == "stau" else 1 << 20,
                            max_stream_data=1 << 21 if MODUS == "stau" else 1 << 16,
                            cipher_suites=suiten.get(MODUS))
    cfg.certificate, cfg.private_key = leaf, leaf_key
    tickets = {}

    def holen(label):
        # "kein0rtt": der Server hat das Ticket vergessen -> voller Handschlag,
        # die fruehen Daten sind abgelehnt.
        return None if MODUS == "kein0rtt" else tickets.get(label)

    server = await serve("127.0.0.1", 0, configuration=cfg, create_protocol=Echo,
                         retry=MODUS in ("retry", "retrykaputt"),
                         session_ticket_handler=lambda t: tickets.__setitem__(t.ticket, t),
                         session_ticket_fetcher=holen)
    port = server._transport.get_extra_info("sockname")[1]
    if MODUS in ("verlust", "korrupt"):
        loop = asyncio.get_running_loop()
        vorn = Verlust(port)
        t, _ = await loop.create_datagram_endpoint(lambda: vorn, local_addr=("127.0.0.1", 0))
        vorn.auf, _ = await loop.create_datagram_endpoint(lambda: Rueck(vorn), remote_addr=("127.0.0.1", port))
        port = t.get_extra_info("sockname")[1]
    if MODUS == "sperre":
        loop = asyncio.get_running_loop()
        vorn = Sperre()
        t, _ = await loop.create_datagram_endpoint(lambda: vorn, local_addr=("127.0.0.1", 0))
        vorn.auf, _ = await loop.create_datagram_endpoint(lambda: SperrRueck(vorn), remote_addr=("127.0.0.1", port))
        port = t.get_extra_info("sockname")[1]
    if MODUS == "stau":
        loop = asyncio.get_running_loop()
        vorn = Stau()
        t, _ = await loop.create_datagram_endpoint(lambda: vorn, local_addr=("127.0.0.1", 0))
        vorn.auf, _ = await loop.create_datagram_endpoint(lambda: StauRueck(vorn), remote_addr=("127.0.0.1", port))
        port = t.get_extra_info("sockname")[1]
    melde("PORT", port)
    await asyncio.sleep(90)


asyncio.run(main())
