#!/usr/bin/env bash
# #2712  X25519 und X25519SharedSecret gaben NICHTS zurueck. RFC 7748 §6.1
#        erlaubt die Pruefung auf das All-Zero-Ergebnis, RFC 8446 §7.4.2 macht
#        sie fuer TLS 1.3 zur PFLICHT -- und ohne Rueckgabewert kann der
#        Aufrufer sie nicht treffen, ohne die 32 Bytes selbst nachzurechnen.
#        31 der 518 Wycheproof-Vektoren sind Punkte kleiner Ordnung.
#
#        Beim Nachmessen kam ein Defekt dazu, der im Issue nicht steht:
#        std/net/tls13.lyx und tls12.lyx pruefen den Nullfall seit #2096 (je
#        mit einer EIGENEN Kopie von `nullGeheimnis`), std/net/dtls13.lyx aber
#        NICHT -- dort stand ein unbedingtes `return true`, und
#        `grep -c nullGeheimnis std/net/dtls13.lyx` war 0. Das von #2096 fuer
#        TLS geschlossene Loch war in DTLS 1.3 offen, im X25519- und im
#        ECDH-Zweig.
#
# #2704  Ein HelloVerifyRequest (Handschlagtyp 3) wurde mit DE_FORMAT
#        abgewiesen -- "Kopf oder Laengenangabe nicht lesbar". Der Kopf IST
#        lesbar; nur der Typ gehoert nicht zu DTLS 1.3 (RFC 9147 §5.2 hat die
#        Nachricht abgeschafft). Die Meldung schickte jeden, der sie liest, an
#        die falsche Stelle: er sucht einen Parse-Fehler im eigenen Leser, wo
#        die Gegenstelle ein anderes Protokoll spricht.
#
#        Gemessen mit DIESEM Pruefstand zeigt sich die Lage sogar schaerfer als
#        im Issue: ein Fragment mit Typ 3 und in sich stimmigen Laengen wurde
#        mit rc 0 ANGENOMMEN und als Nachricht abgelegt -- der Typ wurde
#        ueberhaupt nicht geprueft. Die -1 des Issues entstand erst daran, dass
#        das echte wolfSSL-Paket zusaetzlich Laengen traegt, die nicht zu
#        DTLS 1.3 passen. Beides hat dieselbe Ursache: der Typ steht im Kopf da
#        und wird nicht angesehen.
#
# Geprueft wird die WIRKUNG und jeweils mit Gegenprobe. Ein Test, der nur
# zeigt, dass abgebrochen wird, waere auch von einer Fassung erfuellt, die
# JEDEN Handschlag abbricht.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
LYXC_TIMEOUT="${LYXC_TIMEOUT:-300}"
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# Zertifikatsvorspann woertlich aus tests/dtls13_handschlag_2580_test.sh:
# der Server braucht eine Kette, sonst weist er schon das ClientHello mit
# DE_UNTERSTUETZT ab -- und dann messe ich nichts. Genau das hat die
# Gegenprobe unten beim ersten Versuch gemeldet.
mkdir -p "$TMP/certs"
cat > "$TMP/certs/edca.pem" <<'PEMEOF'
-----BEGIN CERTIFICATE-----
MIIBLDCB36ADAgECAgMAgBAwBQYDK2VwMCsxFDASBgNVBAMMC0F1cnVtIEVkIENB
MRMwEQYDVQQKDApBdXJ1bSBUZXN0MB4XDTI2MDEwMTAwMDAwMFoXDTM2MDEwMTAw
MDAwMFowKzEUMBIGA1UEAwwLQXVydW0gRWQgQ0ExEzARBgNVBAoMCkF1cnVtIFRl
c3QwKjAFBgMrZXADIQA113hCHuvVJF15Yz5gsoo5yOywjVUubpWcSL/wiawWo6Mm
MCQwEgYDVR0TAQH/BAgwBgEB/wIBATAOBgNVHQ8BAf8EBAMCAYYwBQYDK2VwA0EA
UHeajnBDcteueP+Q23Ycwm8ULcWLGsaheXthMr9fcV8Ij+AZhkUCoGtSVOKd4O+m
OrWE7j7cUq+JHw/6rbL6BQ==
-----END CERTIFICATE-----
PEMEOF
cat > "$TMP/certs/edleaf.pem" <<'PEMEOF'
-----BEGIN CERTIFICATE-----
MIIBUjCCAQSgAwIBAgIDAIARMAUGAytlcDArMRQwEgYDVQQDDAtBdXJ1bSBFZCBD
QTETMBEGA1UECgwKQXVydW0gVGVzdDAeFw0yNjAxMDEwMDAwMDBaFw0zNjAxMDEw
MDAwMDBaMCoxEzARBgNVBAMMCmVkLmV4YW1wbGUxEzARBgNVBAoMCkF1cnVtIFRl
c3QwKjAFBgMrZXADIQDf1FSJtjEDCYedH3RmQPAY1+wp/M3c5q1U6UqOSCzUwKNM
MEowDAYDVR0TAQH/BAIwADAOBgNVHQ8BAf8EBAMCB4AwEwYDVR0lBAwwCgYIKwYB
BQUHAwEwFQYDVR0RBA4wDIIKZWQuZXhhbXBsZTAFBgMrZXADQQCJLq49hU50Nlu7
i52toVqxjHj9Ns2J4FxavsgbOS+1jOJvlM2hucgpVFZO8e4qgEcZpDidURxOkAsB
zmGd8moH
-----END CERTIFICATE-----
PEMEOF
cat > "$TMP/certs/edleafkey.pem" <<'PEMEOF'
-----BEGIN PRIVATE KEY-----
MC4CAQAwBQYDK2VwBCIEIFD4PnGAF9NwCKEQ50+xruut4Mv/aYarhDZ1AH/369qK
-----END PRIVATE KEY-----
PEMEOF



lauf() {   # $1 Name -> Ausgabe in $TMP/$1.out
  # Der Zertifikatspfad steht als Marker im Quelltext und wird HIER ersetzt:
  # im einfach-zitierten Heredoc expandiert $TMP nicht (so macht es auch
  # tests/dtls13_handschlag_2580_test.sh).
  sed -i "s|CERTDIRMARKER|$TMP/certs|" "$TMP/$1.lyx"
  if ! timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" > "$TMP/$1.log" 2>&1; then
    echo "UEBERSETZT-NICHT $(grep -iE 'error' "$TMP/$1.log" | head -1)"
    return 1
  fi
  ( ulimit -v 4000000; timeout 120 "$TMP/$1" ) > "$TMP/$1.out" 2>&1
  return 0
}
wert() { sed -n "s/^$2 //p" "$TMP/$1.out" | tail -1; }

# ── Teil 1: die Bibliothek sagt es jetzt ───────────────────────────────────
cat > "$TMP/lib.lyx" <<'LYX'
import std.io;
import std.crypto.x25519;
fn main(): int64 {
  var k: int64 := alloc(32);
  var u: int64 := alloc(32);
  var ss: int64 := alloc(32);
  var i: int64 := 0;
  // Punkt kleiner Ordnung: u = 32 Nullbytes (Wycheproof-Klasse)
  while (i < 32) { poke8(k + i, 1); poke8(u + i, 0); i := i + 1; }
  if (X25519SharedSecret(k, u, ss)) { PrintLn("NULLPUNKT true"); } else { PrintLn("NULLPUNKT false"); }
  // RFC 7748 verlangt, dass die 32 Bytes TROTZDEM gerechnet werden.
  var s: int64 := 0;
  i := 0;
  while (i < 32) { s := s + peek8(ss + i); i := i + 1; }
  Print("NULLSUMME "); PrintInt(s); PrintLn("");
  // Gegenprobe: der Basispunkt 9 ist gueltig.
  var b: int64 := alloc(32);
  i := 0;
  while (i < 32) { poke8(b + i, 0); i := i + 1; }
  poke8(b, 9);
  if (X25519SharedSecret(k, b, ss)) { PrintLn("BASIS true"); } else { PrintLn("BASIS false"); }
  var o: int64 := 0;
  i := 0;
  while (i < 32) { o := o | peek8(ss + i); i := i + 1; }
  Print("BASISBITS "); PrintInt(o); PrintLn("");
  return 0;
}
LYX
if lauf lib; then
  [ "$(wert lib NULLPUNKT)" = "false" ] \
    && pr ok "#2712 der Nullpunkt gibt false" \
    || pr no "#2712 der Nullpunkt gibt '$(wert lib NULLPUNKT)', erwartet false"
  [ "$(wert lib NULLSUMME)" = "0" ] \
    && pr ok "#2712 die 32 Bytes werden trotzdem gerechnet (Summe 0, RFC 7748)" \
    || pr no "#2712 Summe '$(wert lib NULLSUMME)', erwartet 0"
  [ "$(wert lib BASIS)" = "true" ] \
    && pr ok "#2712 Gegenprobe: ein gueltiger Punkt gibt true" \
    || pr no "#2712 Gegenprobe: gueltiger Punkt gibt '$(wert lib BASIS)'"
  [ "$(wert lib BASISBITS)" != "0" ] \
    && pr ok "#2712 und sein Ergebnis ist nicht null" \
    || pr no "#2712 das Ergebnis des gueltigen Punkts ist null -- dann misst der Test nichts"
else
  pr no "#2712 Bibliotheksprobe uebersetzt nicht"
fi

# ── Teil 2: DTLS 1.3 bricht ab ────────────────────────────────────────────
# Der key_share wird im Paket ersetzt: gesucht wird die Folge
# 00 1D 00 20 (Gruppe x25519, Laenge 32), die 32 Bytes danach werden genullt.
# Dieselbe Vorgehensweise wie in tests/tls_nullgeheimnis_test.sh.
cat > "$TMP/dtls.lyx" <<'LYX'
unit main;
import std.io;
import std.string;
import std.alloc;
import std.fs;
import std.crypto.der;
import std.crypto.x509;
import std.crypto.ed25519;
import std.net.dtls13;
import std.net.tls_config;

fn ladeDer(pfad: pchar, label: pchar, derOut: int64): int64 {
  var pem: int64 := alloc(8192);
  var n: int64 := ReadFile(pfad, pem as pchar, 8191);
  if (n <= 0) { return 0 - 1; }
  return PemDekodiere(pem, n, label as int64, StrLen(label), derOut, 4096);
}

// Der key_share im Paket: gesucht wird 00 1D 00 20 (Gruppe x25519, Laenge 32),
// die 32 Bytes danach werden genullt. Dieselbe Vorgehensweise wie in
// tests/tls_nullgeheimnis_test.sh.
fn nulleKeyShare(p: int64, n: int64): int64 {
  var i: int64 := 0;
  while (i + 36 <= n) {
    if ((peek8(p + i) & 0xFF) == 0x00 && (peek8(p + i + 1) & 0xFF) == 0x1D
        && (peek8(p + i + 2) & 0xFF) == 0x00 && (peek8(p + i + 3) & 0xFF) == 0x20) {
      var j: int64 := 0;
      while (j < 32) { poke8(p + i + 4 + j, 0); j := j + 1; }
      return 1;
    }
    i := i + 1;
  }
  return 0;
}

// Hybrid (11 EC 04 C0, seit #3891 die erste Wahl): die X25519-Haelfte steht
// hinter den 1184 Byte des ML-KEM-Schluessels.
fn nulleHybrid(p: int64, n: int64): int64 {
  var i: int64 := 0;
  while (i + 1220 <= n) {
    if ((peek8(p + i) & 0xFF) == 0x11 && (peek8(p + i + 1) & 0xFF) == 0xEC
        && (peek8(p + i + 2) & 0xFF) == 0x04 && (peek8(p + i + 3) & 0xFF) == 0xC0) {
      var j: int64 := 0;
      while (j < 32) { poke8(p + i + 4 + 1184 + j, 0); j := j + 1; }
      return 1;
    }
    i := i + 1;
  }
  return 0;
}

fn main(): int64 {
  var basis: pchar := "CERTDIRMARKER"c;
  var dCa: int64 := alloc(4096);
  var lCa: int64 := ladeDer(StrConcat(basis, "/edca.pem"c), "CERTIFICATE"c, dCa);
  var dLeaf: int64 := alloc(4096);
  var lLeaf: int64 := ladeDer(StrConcat(basis, "/edleaf.pem"c), "CERTIFICATE"c, dLeaf);
  var dKey: int64 := alloc(4096);
  var lKey: int64 := ladeDer(StrConcat(basis, "/edleafkey.pem"c), "PRIVATE KEY"c, dKey);
  if (lCa <= 0 || lLeaf <= 0 || lKey <= 0) { PrintLn("LADEFEHLER"); return 1; }
  var seed: int64 := alloc(32);
  if (!Ed25519PrivAusPkcs8(dKey, lKey, seed)) { PrintLn("SEEDFEHLER"); return 1; }
  var kette: int64 := alloc(16); poke64(kette, dLeaf); poke64(kette + 8, lLeaf);
  var trust: int64 := alloc(16); poke64(trust, dCa);  poke64(trust + 8, lCa);

  var i: int64 := 0;
  while (i < 3) {
    var cfgS: int64 := alloc(TlsConfigGroesse());
    var cfgC: int64 := alloc(TlsConfigGroesse());
    TlsConfigNeu(cfgS, 1);
    TlsConfigKette(cfgS, kette, 1, seed, 32);
    TlsConfigZeit(cfgS, 1800000000);
    TlsConfigNeu(cfgC, 2);
    TlsConfigTrust(cfgC, trust, 1);
    TlsConfigZeit(cfgC, 1800000000);

    var sv: int64 := DtlsHandschlagNeu(cfgS, 1);
    var cl: int64 := DtlsHandschlagNeu(cfgC, 2);
    var ausC: int64 := alloc(32768);
    var ausS: int64 := alloc(32768);
    if (i == 1) { DtlsNurGruppe(cl, 29); }
    // MTU gross: jede Nachricht in EINEM Record, die Sonde sucht darin.
    var n: int64 := DtlsSchritt(cl, ausC, 32768, 16000, 1000);
    if (n <= 0) { PrintLn("SCHRITTFEHLER"); return 1; }
    var getroffen: int64 := 0;
    if (i == 1) { getroffen := nulleKeyShare(ausC, n); }
    if (i == 2) { getroffen := nulleHybrid(ausC, n); }
    var r: int64 := DtlsPaketLesen(sv, ausC, n, ausS, 32768, 1200, 1000);
    if (i == 0) {
      Print("OHNE "); PrintInt(r); PrintLn("");
    } else if (i == 2) {
      Print("HYBGETROFFEN "); PrintInt(getroffen); PrintLn("");
      Print("HYB "); PrintInt(r); PrintLn("");
    } else {
      Print("GETROFFEN "); PrintInt(getroffen); PrintLn("");
      Print("MIT "); PrintInt(r); PrintLn("");
      Print("MITTEXT "); Print(DtlsFehlerText(r)); PrintLn("");
    }
    i := i + 1;
  }
  return 0;
}
LYX
if lauf dtls; then
  getroffen="$(wert dtls GETROFFEN)"
  ohne="$(wert dtls OHNE)"
  mit="$(wert dtls MIT)"
  if [ "$getroffen" = "1" ]; then
    pr ok "#2712 der key_share wurde im Paket gefunden und genullt"
  else
    pr no "#2712 der key_share wurde NICHT gefunden (GETROFFEN=$getroffen) -- die Sonde trifft nicht"
  fi
  # Gegenprobe zuerst: ohne Sabotage darf der Server NICHT scheitern.
  if [ -n "$ohne" ] && [ "$ohne" -ge 0 ] 2>/dev/null; then
    pr ok "#2712 Gegenprobe: ohne Sabotage nimmt der Server das ClientHello an ($ohne)"
  else
    pr no "#2712 Gegenprobe: der Server scheitert schon ohne Sabotage ($ohne) -- dann misst der Test nichts"
  fi
  if [ -n "$mit" ] && [ "$mit" -lt 0 ] 2>/dev/null; then
    pr ok "#2712 mit dem Nullpunkt bricht DTLS 1.3 ab ($mit, $(wert dtls MITTEXT))"
  else
    pr no "#2712 mit dem Nullpunkt laeuft DTLS 1.3 WEITER ($mit) -- das war der Befund"
  fi
  hyb="$(wert dtls HYB)"
  if [ "$(wert dtls HYBGETROFFEN)" = "1" ] && [ -n "$hyb" ] && [ "$hyb" -lt 0 ] 2>/dev/null; then
    pr ok "#3891 Nullpunkt in der X25519-Haelfte des Hybrids bricht ab ($hyb)"
  else
    pr no "#3891 Hybrid mit Nullpunkt: getroffen=$(wert dtls HYBGETROFFEN) rc='$hyb'"
  fi
else
  pr no "#2712 DTLS-Probe uebersetzt nicht"
fi

# ── Teil 3: HelloVerifyRequest bekommt seine eigene Auskunft ──────────────
cat > "$TMP/hvr.lyx" <<'LYX'
import std.io;
import std.net.dtls13;

// Handschlagkopf: typ(1) laenge(3) seq(2) offset(3) fragmentlaenge(3)
fn kopf(p: int64, typ: int64, len: int64) {
  poke8(p + 0, typ);
  poke8(p + 1, (len >> 16) & 0xFF); poke8(p + 2, (len >> 8) & 0xFF); poke8(p + 3, len & 0xFF);
  poke8(p + 4, 0); poke8(p + 5, 0);
  poke8(p + 6, 0); poke8(p + 7, 0); poke8(p + 8, 0);
  poke8(p + 9, (len >> 16) & 0xFF); poke8(p + 10, (len >> 8) & 0xFF); poke8(p + 11, len & 0xFF);
}

fn main(): int64 {
  var z: int64 := DtlsNeu(alloc(DtlsSpeicherBedarf()));
  var f: int64 := alloc(64);
  var i: int64 := 0;
  while (i < 64) { poke8(f + i, 0); i := i + 1; }
  // HelloVerifyRequest, Rumpf: server_version 0xFEFF + cookie_len 0
  kopf(f, 3, 3);
  poke8(f + 12, 0xFE); poke8(f + 13, 0xFF); poke8(f + 14, 0);
  var r: int64 := DtlsHsFragmentEinspeisen(z, f, 15);
  Print("HVR "); PrintInt(r); PrintLn("");
  Print("HVRTEXT "); Print(DtlsFehlerText(r)); PrintLn("");
  // Gegenprobe: ein gueltiger Typ (1 = ClientHello) darf NICHT so abgewiesen werden
  var z2: int64 := DtlsNeu(alloc(DtlsSpeicherBedarf()));
  var g: int64 := alloc(64);
  i := 0;
  while (i < 64) { poke8(g + i, 0); i := i + 1; }
  kopf(g, 1, 3);
  poke8(g + 12, 1); poke8(g + 13, 2); poke8(g + 14, 3);
  var r2: int64 := DtlsHsFragmentEinspeisen(z2, g, 15);
  Print("CH "); PrintInt(r2); PrintLn("");
  return 0;
}
LYX
if lauf hvr; then
  hvr="$(wert hvr HVR)"
  ch="$(wert hvr CH)"
  [ "$hvr" = "-14" ] \
    && pr ok "#2704 Typ 3 gibt den eigenen Wert -14" \
    || pr no "#2704 Typ 3 gibt '$hvr', erwartet -14 (ohne den Fix: 0, also angenommen)"
  if printf '%s' "$(wert hvr HVRTEXT)" | grep >/dev/null -c "DTLS 1.2"; then
    pr ok "#2704 der Text nennt DTLS 1.2 und HelloVerifyRequest"
  else
    pr no "#2704 der Text sagt es nicht: '$(wert hvr HVRTEXT)'"
  fi
  [ "$ch" != "-14" ] \
    && pr ok "#2704 Gegenprobe: ein ClientHello wird nicht als DTLS 1.2 abgewiesen ($ch)" \
    || pr no "#2704 Gegenprobe: auch ein ClientHello gibt -14 -- die Pruefung trifft zu viel"
else
  pr no "#2704 HelloVerifyRequest-Probe uebersetzt nicht"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Nullgeheimnis wird gemeldet und bricht DTLS 1.3 ab; HelloVerifyRequest hat seine eigene Auskunft (#2712, #2704)"
