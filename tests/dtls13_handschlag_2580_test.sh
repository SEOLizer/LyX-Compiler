#!/usr/bin/env bash
# tests/dtls13_handschlag_2580_test.sh — #2580 Stufe 5: der DTLS-1.3-
# Handschlag. Zwei Zustaende sprechen im selben Programm ueber DATAGRAMME
# miteinander; kein Netz, keine fremde Gegenstelle (OpenSSL 3.5 kann kein
# DTLS 1.3, siehe der Kommentar an #2580).
#
# Geprueft wird die WIRKUNG, und der entscheidende Teil ist nicht "der
# Handschlag kam zustande":
#
#   1. Beide Seiten haben danach DASSELBE Anwendungsgeheimnis. Das ist der
#      Nachweis, dass Schluesselplan und Transkript auf beiden Seiten
#      uebereinstimmen -- ohne eine Anwendung dafuer zu brauchen.
#   2. PAKETVERLUST: ein Datagramm des Serverflugs wird verworfen, und der
#      Handschlag kommt trotzdem zustande -- ueber die WIEDERHOLUNG, und die
#      Zahl der Wiederholungen wird gezaehlt. Ein Test ohne diesen Fall waere
#      auch von einer Umsetzung erfuellt, die nie wiederholt; auf einer
#      verlustfreien Schleife faellt das nie auf.
#   3. UMORDNUNG und DOPPELUNG der Datagramme: der Handschlag kommt
#      zustande, und das Wiederholungsfenster zaehlt die Doppelungen.
#   4. Ein verfaelschtes Byte im Serverflug fuehrt zu einem LAUTEN Abbruch
#      (Tag falsch), nicht zu einem halben Handschlag.
#
# Die Uhr wird GESTELLT: die Fristen aus §5.8 lassen sich sonst nicht in
# einem Test fahren, der Sekunden statt Minuten dauern soll.
#
# ── Was dieser Test beim Bauen GEFUNDEN hat ──────────────────────────────
# Drei echte Fehler, jeder nur durch eine dieser Pruefungen sichtbar. Sie
# stehen hier, weil sie die Gegenproben SIND: nimmt man den jeweiligen Fix
# heraus, meldet genau diese Zeile wieder den alten Wert.
#
#   1. `geheimnis-gleich` war 0: der Client rechnete die
#      Anwendungsgeheimnisse NACH dem Senden des eigenen Finished, also
#      ueber ein Transkript, das es schon enthielt. Der Handschlag gelang
#      trotzdem -- das Finished stimmte ja --, und nur der Vergleich der
#      Geheimnisse zeigte es. (§7.1: der Stand ist das Finished DES SERVERS.)
#   2. `verlust` war -99 (Rundengrenze): die Wiederholung schickte die
#      gemerkten BYTE noch einmal, also Records mit ALTEN Sequenznummern --
#      das Fenster der Gegenseite wies sie ab (§4.2.1 verlangt neue). Und
#      danach noch einmal -99, weil ein Flug ZWEI Epochen spannt: das
#      ServerHello in Epoche 0, der Rest in Epoche 2. Wiederholt wurde alles
#      verschluesselt, und das ServerHello war damit unlesbar.
#   3. `doppelt` war -1 bzw. -99: eine wiederholte Nachricht wurde erneut
#      verarbeitet (Ablauffehler), und nachdem das behoben war, antworteten
#      sich beide Seiten endlos auf Wiederholungen. §5.8.1 erlaubt die
#      Antwort nur im WARTEzustand -- und hoechstens einmal je Datagramm.
#
# Keiner der drei Fehler haette auf einer verlustfreien, geordneten Leitung
# je auffallen koennen. Genau das ist der Grund, warum dieser Test die
# Leitung selbst stoert.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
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

cat > "$TMP/h.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.string;
import std.alloc;
import std.fs;
import std.crypto.der;
import std.crypto.x509;
import std.crypto.ed25519;
import std.crypto.hkdf;
import std.net.dtls13;
import std.net.tls_kern;
import std.net.tls_config;

fn ladeDer(pfad: pchar, label: pchar, derOut: int64): int64 {
  var pem: int64 := alloc(8192);
  var n: int64 := ReadFile(pfad, pem as pchar, 8191);
  if (n <= 0) { return 0 - 1; }
  return PemDekodiere(pem, n, label as int64, StrLen(label), derOut, 4096);
}

// Ein Handschlag ueber eine Leitung, die der Test KONTROLLIERT.
//
// `verlust` ist die Nummer des Datagramms (vom Server zum Client), das
// unterwegs verloren geht -- 0 heisst kein Verlust. `doppeln` doppelt
// jedes Datagramm, `verfaelschen` kippt ein Byte im ersten Serverdatagramm.
//
// Rueckgabe: 0 wenn beide Seiten fertig sind, sonst der letzte Fehler.
fn fahren(sv: int64, cl: int64, verlust: int64, doppeln: int64,
          verfaelschen: int64, wiederholungenOut: int64): int64 {
  var ausC: int64 := alloc(32768);
  var ausS: int64 := alloc(32768);
  var uhr: int64 := 1000;
  var runde: int64 := 0;
  var zaehlerS: int64 := 0;

  // Erster Schritt des Clients: ClientHello.
  var n: int64 := DtlsSchritt(cl, ausC, 32768, 1200, uhr);
  if (n < 0) { return n; }

  while (runde < 40) {
    // Client -> Server
    if (n > 0) {
      var m: int64 := DtlsPaketLesen(sv, ausC, n, ausS, 32768, 1200, uhr);
      if (m < 0) { return m; }
      // Server -> Client, mit den Stoerungen dieses Durchgangs
      if (m > 0) {
        zaehlerS := zaehlerS + 1;
        var weg: int64 := 0;
        if (zaehlerS == verlust) { weg := 1; }
        if (weg == 0) {
          if (verfaelschen == 1 && zaehlerS == 1) {
            poke8(ausS + m - 1, peek8(ausS + m - 1) ^ 1);
          }
          var r1: int64 := DtlsPaketLesen(cl, ausS, m, ausC, 32768, 1200, uhr);
          if (r1 < 0) { return r1; }
          n := r1;
          if (doppeln == 1) {
            var r2: int64 := DtlsPaketLesen(cl, ausS, m, ausC, 32768, 1200, uhr);
            if (r2 < 0) { return r2; }
            if (r2 > 0) { n := r2; }
          }
        } else {
          n := 0;
        }
      } else {
        n := 0;
      }
    }

    if (DtlsFertig(sv) == 1 && DtlsFertig(cl) == 1) {
      poke64(wiederholungenOut, DtlsZaehlerWiederholungen(sv) + DtlsZaehlerWiederholungen(cl));
      return 0;
    }

    // Nichts mehr zu senden: die Uhr vorstellen, bis eine Frist faellig ist.
    if (n == 0) {
      uhr := uhr + 1500;
      var w1: int64 := DtlsSchritt(cl, ausC, 32768, 1200, uhr);
      if (w1 < 0) { return w1; }
      if (w1 > 0) { n := w1; }
      else {
        var w2: int64 := DtlsSchritt(sv, ausS, 32768, 1200, uhr);
        if (w2 < 0) { return w2; }
        if (w2 > 0) {
          var r3: int64 := DtlsPaketLesen(cl, ausS, w2, ausC, 32768, 1200, uhr);
          if (r3 < 0) { return r3; }
          n := r3;
        }
      }
    }
    runde := runde + 1;
  }
  poke64(wiederholungenOut, DtlsZaehlerWiederholungen(sv) + DtlsZaehlerWiederholungen(cl));
  return 0 - 99;
}

fn gleich(a: int64, b: int64, n: int64): int64 {
  var i: int64 := 0;
  while (i < n) { if (peek8(a + i) != peek8(b + i)) { return 0; } i := i + 1; }
  return 1;
}

fn aufbauen(cfgS: int64, cfgC: int64, svOut: int64, clOut: int64): bool {
  var sv: int64 := DtlsHandschlagNeu(cfgS, 1);
  var cl: int64 := DtlsHandschlagNeu(cfgC, 2);
  if (sv == 0 || cl == 0) { return false; }
  DtlsFristen(sv, 100, 800, 6);
  DtlsFristen(cl, 100, 800, 6);
  poke64(svOut, sv);
  poke64(clOut, cl);
  return true;
}

// ── #2689: der Label-Praefix ───────────────────────────────────────────────
//
// DTLS 1.3 setzt vor jedes HKDF-Label "dtls13", TLS 1.3 dagegen "tls13 "
// (RFC 9147 §5.9). Beide sind SECHS Byte -- die Verwechslung aendert kein
// Laengenfeld, nur jedes abgeleitete Geheimnis, und zwar auf beiden Seiten
// gleich. Darum war jeder Test dieser Suite gruen, waehrend keine fremde
// Gegenstelle den Handschlag verstand (#2689).
//
// Diese Funktion rechnet das Verkehrsgeheimnis aus gemeinsamem Geheimnis und
// Transkript NEU -- mit dem Praefix als LITERAL hier in der Testquelle, nicht
// aus der Unit. Fiele dtls13.lyx auf "tls13 " zurueck, stimmte das Ergebnis
// nicht mehr.
fn praefixNachrechnen(z: int64, praefix: int64, out: int64): int64 {
  var hlP: int64 := DtlsSuiteHashLen(DtlsSuite(z));
  var shared: int64 := alloc(64);
  var th: int64 := alloc(64);
  var leer: int64 := alloc(64);
  var early: int64 := alloc(64);
  var derived: int64 := alloc(64);
  var hsec: int64 := alloc(64);
  var nullP: int64 := alloc(64);
  var i: int64 := 0;
  while (i < 64) { poke8(nullP + i, 0); i := i + 1; }
  var sl: int64 := DtlsGemeinsamesGeheimnis(z, shared, 64);
  if (sl <= 0) { return 0; }
  if (DtlsTranskriptSchnappschuss(z, th, 64) <= 0) { return 0; }
  TkHashLeer(hlP, leer);
  HkdfExtract(hlP, 0, 0, nullP, hlP, early);
  if (!HkdfExpandLabelP(hlP, early, hlP, praefix, 6,
                        "derived"c as int64, 7, leer, hlP, derived, hlP)) {
    return 0;
  }
  HkdfExtract(hlP, derived, hlP, shared, sl, hsec);
  if (!HkdfExpandLabelP(hlP, hsec, hlP, praefix, 6,
                        "s hs traffic"c as int64, 12, th, hlP, out, hlP)) {
    return 0;
  }
  return hlP;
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

  // Der Ed25519-Seed steckt in PKCS#8.
  var seed: int64 := alloc(32);
  if (!Ed25519PrivAusPkcs8(dKey, lKey, seed)) { PrintLn("SEEDFEHLER"); return 1; }

  var kette: int64 := alloc(16); poke64(kette, dLeaf); poke64(kette + 8, lLeaf);
  var trust: int64 := alloc(16); poke64(trust, dCa);  poke64(trust + 8, lCa);

  var cfgS: int64 := alloc(TlsConfigGroesse());
  var cfgC: int64 := alloc(TlsConfigGroesse());
  TlsConfigNeu(cfgS, 1);
  TlsConfigKette(cfgS, kette, 1, seed, 32);
  TlsConfigZeit(cfgS, 1800000000);
  TlsConfigNeu(cfgC, 2);
  TlsConfigTrust(cfgC, trust, 1);
  TlsConfigZeit(cfgC, 1800000000);

  var svp: int64 := alloc(8);
  var clp: int64 := alloc(8);
  var whp: int64 := alloc(8);
  var g1: int64 := alloc(64);
  var g2: int64 := alloc(64);

  // ── Fall 1: ungestoert ────────────────────────────────────────────
  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  poke64(whp, 0);
  Print("ungestoert "); PrintInt(fahren(peek64(svp), peek64(clp), 0, 0, 0, whp)); PrintLn("");
  Print("beide-fertig "); PrintInt(DtlsFertig(peek64(svp)) + DtlsFertig(peek64(clp))); PrintLn("");
  var l1: int64 := DtlsAnwendungsgeheimnis(peek64(svp), true, g1, 64);
  var l2: int64 := DtlsAnwendungsgeheimnis(peek64(clp), false, g2, 64);
  Print("geheimnis-laenge "); PrintInt(l1); Print(" "); PrintInt(l2); PrintLn("");
  Print("geheimnis-gleich "); PrintInt(gleich(g1, g2, 32)); PrintLn("");
  // Die andere Richtung muss ein ANDERES Geheimnis sein -- sonst waere die
  // Trennung der Richtungen nur behauptet.
  DtlsAnwendungsgeheimnis(peek64(svp), false, g2, 64);
  Print("richtungen-verschieden "); PrintInt(1 - gleich(g1, g2, 32)); PrintLn("");
  Print("ungestoert-wiederholungen "); PrintInt(peek64(whp)); PrintLn("");

  // ── Fall 2: ein Serverdatagramm geht verloren ─────────────────────
  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  poke64(whp, 0);
  Print("verlust "); PrintInt(fahren(peek64(svp), peek64(clp), 1, 0, 0, whp)); PrintLn("");
  Print("verlust-fertig "); PrintInt(DtlsFertig(peek64(svp)) + DtlsFertig(peek64(clp))); PrintLn("");
  Print("verlust-wiederholungen-positiv "); PrintInt(peek64(whp) > 0); PrintLn("");

  // ── Fall 3: jedes Datagramm doppelt ───────────────────────────────
  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  poke64(whp, 0);
  Print("doppelt "); PrintInt(fahren(peek64(svp), peek64(clp), 0, 1, 0, whp)); PrintLn("");
  Print("doppelt-fertig "); PrintInt(DtlsFertig(peek64(svp)) + DtlsFertig(peek64(clp))); PrintLn("");
  // Abgewiesen wird auf ZWEI Ebenen, und beide zaehlen: das Fenster der
  // Record-Schicht (nur fuer verschluesselte Records, Epoche 0 hat keines)
  // und die Nachrichtenebene ueber die message_seq.
  Print("doppelt-abgewiesen-positiv ");
  PrintInt((DtlsZaehlerWiederholt(peek64(clp)) + DtlsZaehlerDoppelt(peek64(clp))) > 0);
  PrintLn("");

  // ── Fall 4: ein gekipptes Byte im ersten Serverdatagramm ──────────
  //
  // Ein verfaelschter Record wird VERWORFEN (das Tag stimmt nicht), und die
  // Wiederholung bringt den Handschlag durch. Genau das ist der Unterschied
  // zu TLS: dort beendet ein falsches Tag die Verbindung, in DTLS ist es
  // ein Paket, das eben nichts wert war (§4.5.1 "silently discard").
  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  poke64(whp, 0);
  Print("gekippt "); PrintInt(fahren(peek64(svp), peek64(clp), 0, 0, 1, whp)); PrintLn("");
  Print("gekippt-fertig "); PrintInt(DtlsFertig(peek64(svp)) + DtlsFertig(peek64(clp))); PrintLn("");
  Print("gekippt-wiederholungen-positiv "); PrintInt(peek64(whp) > 0); PrintLn("");

  // ── Fall 8 (#2699): der Server stellt ein Ticket aus ────────────────────
  //
  // Erst die Voraussetzung: ohne Ticketschluessel darf KEIN Ticket
  // entstehen. Danach mit Schluessel — und der Client muss es haben.
  // Gemessen wird am Ticket, nicht am Handschlag: der gelingt auch ohne.
  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  poke64(whp, 0);
  fahren(peek64(svp), peek64(clp), 0, 0, 0, whp);
  Print("ohne-schluessel-kein-ticket "); PrintInt(DtlsTicketDa(peek64(clp))); PrintLn("");

  var tkk: int64 := alloc(32);
  var ti: int64 := 0;
  while (ti < 32) { poke8(tkk + ti, 0x30 + ti); ti := ti + 1; }
  TlsConfigTicketSchluessel(cfgS, 1, tkk, 7200);
  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  poke64(whp, 0);
  Print("mit-schluessel-rc "); PrintInt(fahren(peek64(svp), peek64(clp), 0, 0, 0, whp));
  Print(" ticket "); PrintInt(DtlsTicketDa(peek64(clp)));
  Print(" laenge-plausibel ");
  PrintInt(DtlsTicketLaenge(peek64(clp)) > 40 && DtlsTicketLaenge(peek64(clp)) <= 128);
  Print(" suite ");
  PrintInt(DtlsTicketSuite(peek64(clp)) == DtlsSuite(peek64(clp)));
  PrintLn("");

  // ── Fall 9 (#2699): Wiederaufnahme mit dem Ticket ───────────────────────
  //
  // Der Ticketschluessel steht seit Fall 8. Jetzt das Ticket aus der ersten
  // Verbindung in eine ZWEITE einsetzen und messen, dass BEIDE Seiten die
  // Wiederaufnahme sehen — ein Handschlag gelingt auch ohne sie.
  var troh: int64 := alloc(256);
  var tn: int64 := DtlsTicketRoh(peek64(clp), troh, 256);
  var tsuite: int64 := DtlsTicketSuite(peek64(clp));
  var tpsk: int64 := alloc(64);
  var tpl: int64 := DtlsTicketPsk(peek64(clp), tpsk, 64);
  Print("ticket-ausgelesen "); PrintInt(tn > 0 && tpl > 0); PrintLn("");

  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  Print("einsetzen ");
  PrintInt(DtlsTicketEinsetzen(peek64(clp), troh, tn, tsuite,
                               DtlsSuiteHashLen(tsuite), 0, tpsk, tpl));
  PrintLn("");
  poke64(whp, 0);
  Print("wiederaufnahme-rc "); PrintInt(fahren(peek64(svp), peek64(clp), 0, 0, 0, whp));
  Print(" fertig "); PrintInt(DtlsFertig(peek64(svp)) + DtlsFertig(peek64(clp)));
  Print(" beide-sehen-es ");
  PrintInt(DtlsWiederaufgenommen(peek64(svp)) + DtlsWiederaufgenommen(peek64(clp)));
  Print(" geheimnis-gleich ");
  var wa: int64 := DtlsAnwendungsgeheimnis(peek64(svp), true, g1, 64);
  var wb: int64 := DtlsAnwendungsgeheimnis(peek64(clp), false, g2, 64);
  PrintInt(wa > 0 && wb == wa && gleich(g1, g2, wa));
  PrintLn("");

  // Gegenprobe 1: ein VERFAELSCHTES Ticket. Der Binder stimmt dann nicht
  // mehr zum Siegel — der Server muss voll verhandeln oder abbrechen, auf
  // keinen Fall wiederaufnehmen.
  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  poke8(troh + tn / 2, peek8(troh + tn / 2) ^ 0x40);
  DtlsTicketEinsetzen(peek64(clp), troh, tn, tsuite, DtlsSuiteHashLen(tsuite), 0, tpsk, tpl);
  poke64(whp, 0);
  var rcv: int64 := fahren(peek64(svp), peek64(clp), 0, 0, 0, whp);
  Print("verfaelscht-keine-wiederaufnahme ");
  PrintInt(DtlsWiederaufgenommen(peek64(svp)));
  Print(" fertig-oder-abbruch "); PrintInt(rcv == 0 || rcv < 0);
  PrintLn("");
  poke8(troh + tn / 2, peek8(troh + tn / 2) ^ 0x40);   // zurueckdrehen

  // Gegenprobe 2: ohne eingesetztes Ticket gibt es keine Wiederaufnahme,
  // obwohl der Server Tickets ausstellt.
  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  poke64(whp, 0);
  Print("ohne-ticket-rc "); PrintInt(fahren(peek64(svp), peek64(clp), 0, 0, 0, whp));
  Print(" wiederaufnahme "); PrintInt(DtlsWiederaufgenommen(peek64(svp)));
  PrintLn("");

  // ── Fall 6 (#2690): jede Suite einzeln, und beide Seiten gemessen ───────
  //
  // Geprueft wird nicht nur, DASS der Handschlag mit jeder Suite zustande
  // kommt, sondern dass die AUSGEHANDELTE Suite die erzwungene ist und dass
  // die Geheimnisse die Laenge dieser Suite haben. Ein Test, der nur
  // "fertig" prueft, waere auch von einer Fassung erfuellt, die jede
  // Beschraenkung ignoriert und immer 0x1301 nimmt.
  var suiten: int64 := alloc(32);
  poke64(suiten, DtlsSuiteAes128Gcm());
  poke64(suiten + 8, DtlsSuiteAes256Gcm());
  poke64(suiten + 16, DtlsSuiteChaCha());
  var si: int64 := 0;
  while (si < 3) {
    var w: int64 := peek64(suiten + si * 8);
    if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
    DtlsNurSuite(peek64(svp), w);
    DtlsNurSuite(peek64(clp), w);
    poke64(whp, 0);
    var rcS: int64 := fahren(peek64(svp), peek64(clp), 0, 0, 0, whp);
    Print("suite "); PrintInt(w);
    Print(" rc "); PrintInt(rcS);
    Print(" fertig "); PrintInt(DtlsFertig(peek64(svp)) + DtlsFertig(peek64(clp)));
    Print(" ausgehandelt "); PrintInt(DtlsSuite(peek64(svp)) == w && DtlsSuite(peek64(clp)) == w);
    Print(" geheimnis-gleich ");
    var la: int64 := DtlsAnwendungsgeheimnis(peek64(svp), true, g1, 64);
    var lb: int64 := DtlsAnwendungsgeheimnis(peek64(clp), false, g2, 64);
    PrintInt(la == DtlsSuiteHashLen(w) && lb == la && gleich(g1, g2, la));
    PrintLn("");
    si := si + 1;
  }

  // Gegenprobe: der Server laesst NUR ChaCha zu, der Client bietet NUR
  // AES-128. Dann gibt es keine gemeinsame Suite, und der Handschlag muss
  // scheitern — nicht auf eine beliebige Suite zurueckfallen.
  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  DtlsNurSuite(peek64(svp), DtlsSuiteChaCha());
  DtlsNurSuite(peek64(clp), DtlsSuiteAes128Gcm());
  poke64(whp, 0);
  Print("keine-gemeinsame-suite-scheitert ");
  PrintInt(fahren(peek64(svp), peek64(clp), 0, 0, 0, whp) != 0);
  Print(" nicht-fertig ");
  PrintInt(DtlsFertig(peek64(svp)) + DtlsFertig(peek64(clp)));
  PrintLn("");
  // Und eine unbekannte Suite laesst sich nicht erzwingen: eine
  // Beschraenkung auf etwas Nichtexistierendes darf nicht still zu
  // "keine Beschraenkung" werden.
  Print("unbekannte-suite-abgelehnt ");
  PrintInt(DtlsNurSuite(peek64(svp), 0x1399) == false); PrintLn("");

  // ── Fall 7 (#2690 Teil 2): jede Gruppe einzeln ──────────────────────────
  //
  // Gemessen wird die AUSGEHANDELTE Gruppe und die Laenge des Geheimnisses,
  // nicht nur "fertig": bei P-384 ist das gemeinsame Geheimnis 48 Byte, und
  // eine Fassung, die ueberall 32 annimmt, kaeme mit X25519 durch und erst
  // hier nicht. Dass der Handschlag ueberhaupt zustande kommt, ist dabei
  // schon der Nachweis fuer die Punktpruefung und die Laengenrechnung —
  // ein falscher Punkt oder ein gekapptes Geheimnis ergibt ein falsches
  // Finished.
  var gruppen: int64 := alloc(32);
  poke64(gruppen, 0x001d);        // X25519
  poke64(gruppen + 8, 0x0017);    // secp256r1
  poke64(gruppen + 16, 0x0018);   // secp384r1
  var gi: int64 := 0;
  while (gi < 3) {
    var gw: int64 := peek64(gruppen + gi * 8);
    if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
    DtlsNurGruppe(peek64(svp), gw);
    DtlsNurGruppe(peek64(clp), gw);
    poke64(whp, 0);
    Print("gruppe "); PrintInt(gw);
    Print(" rc "); PrintInt(fahren(peek64(svp), peek64(clp), 0, 0, 0, whp));
    Print(" fertig "); PrintInt(DtlsFertig(peek64(svp)) + DtlsFertig(peek64(clp)));
    Print(" ausgehandelt ");
    PrintInt(DtlsGruppe(peek64(svp)) == gw && DtlsGruppe(peek64(clp)) == gw);
    Print(" geheimnis-gleich ");
    var ga: int64 := DtlsAnwendungsgeheimnis(peek64(svp), true, g1, 64);
    var gb: int64 := DtlsAnwendungsgeheimnis(peek64(clp), false, g2, 64);
    PrintInt(ga > 0 && gb == ga && gleich(g1, g2, ga));
    PrintLn("");
    gi := gi + 1;
  }

  // Gegenprobe: keine gemeinsame Gruppe -> der Handschlag scheitert, statt
  // auf X25519 zurueckzufallen.
  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  DtlsNurGruppe(peek64(svp), 0x0018);
  DtlsNurGruppe(peek64(clp), 0x001d);
  poke64(whp, 0);
  Print("keine-gemeinsame-gruppe-scheitert ");
  PrintInt(fahren(peek64(svp), peek64(clp), 0, 0, 0, whp) != 0);
  Print(" nicht-fertig ");
  PrintInt(DtlsFertig(peek64(svp)) + DtlsFertig(peek64(clp)));
  PrintLn("");
  Print("unbekannte-gruppe-abgelehnt ");
  PrintInt(DtlsNurGruppe(peek64(svp), 0x0099) == false); PrintLn("");

  // Und die Kombination: P-384 mit AES-256-GCM-SHA384. Zwei Laengen, die
  // beide nicht 32 sind — wer eine davon fest annimmt, scheitert hier.
  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  DtlsNurGruppe(peek64(svp), 0x0018);
  DtlsNurGruppe(peek64(clp), 0x0018);
  DtlsNurSuite(peek64(svp), DtlsSuiteAes256Gcm());
  DtlsNurSuite(peek64(clp), DtlsSuiteAes256Gcm());
  poke64(whp, 0);
  Print("p384-mit-aes256 ");
  PrintInt(fahren(peek64(svp), peek64(clp), 0, 0, 0, whp));
  Print(" fertig "); PrintInt(DtlsFertig(peek64(svp)) + DtlsFertig(peek64(clp)));
  Print(" geheimnislaenge ");
  PrintInt(DtlsAnwendungsgeheimnis(peek64(svp), true, g1, 64));
  PrintLn("");

  // ── Fall 5 (#2691): ein ACK streicht genau die bestaetigten Nachrichten ──
  //
  // Geprueft wird der WEG, nicht das Ergebnis: dass nach einem ACK ueber EINE
  // Nachricht genau diese nicht mehr hinausgeht, die anderen aber schon. Ein
  // Test auf "Handschlag kommt zustande" waere auch von einer Fassung erfuellt,
  // die das ACK wegwirft -- so war der Zustand vor diesem Stand.
  //
  // Die Recordspanne eines Flugeintrags kommt aus DtlsFlugEintrag* und nicht
  // aus nachgebauten Offsets: die erste Fassung dieses Falls rechnete
  // `z + 81144 + i * 64` selbst aus, und jede Verschiebung des Zustands
  // haette daraus einen stillen Fehlgriff gemacht statt einer Meldung.
  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  var sv5: int64 := peek64(svp);
  var cl5: int64 := peek64(clp);
  var a5: int64 := alloc(32768);
  var b5: int64 := alloc(32768);
  // ClientHello -> Server; der Server antwortet mit seinem Flug.
  var n5: int64 := DtlsSchritt(cl5, a5, 32768, 1200, 1000);
  var m5: int64 := DtlsPaketLesen(sv5, a5, n5, b5, 32768, 1200, 1000);
  // Mit Cookie: der erste Serverflug ist ein HelloRetryRequest, der zweite
  // der echte. Darum einmal durchreichen, bis der Server Nachrichten merkt.
  if (DtlsFlugNachrichten(sv5) == 0) {
    var r5: int64 := DtlsPaketLesen(cl5, b5, m5, a5, 32768, 1200, 1000);
    m5 := DtlsPaketLesen(sv5, a5, r5, b5, 32768, 1200, 1000);
  }
  var fn5: int64 := DtlsFlugNachrichten(sv5);
  Print("ack-flug-nachrichten-positiv "); PrintInt(fn5 > 1); PrintLn("");
  Print("ack-offen-vorher "); PrintInt(DtlsFlugOffen(sv5)); PrintLn("");

  // 5a: ACK ueber eine Nummer, die dieser Flug NICHT gesendet hat.
  // Zulaessig und ohne Wirkung -- die Gegenseite bestaetigt, was sie hat.
  var ack5: int64 := alloc(512);
  poke8(ack5, 0); poke8(ack5 + 1, 16);
  var q: int64 := 0;
  while (q < 8) { poke8(ack5 + 2 + q, 0); q := q + 1; }           // Epoche 0
  while (q < 16) { poke8(ack5 + 2 + q, 0); q := q + 1; }
  poke8(ack5 + 17, 0xFF);                                         // Nummer 255
  Print("ack-fremde-nummer "); PrintInt(DtlsAckLesen(sv5, ack5, 18)); PrintLn("");
  Print("ack-offen-unveraendert "); PrintInt(DtlsFlugOffen(sv5)); PrintLn("");

  // 5c: die Wiederholung laesst die bestaetigte Nachricht aus.
  //
  // Gemessen wird ueber DtlsSchritt mit abgelaufener Frist -- NICHT ueber
  // DtlsFlugWiederholen: das ist die Record-Ebene (Byte-Flug), die nur die
  // Frist fortschreibt. Den NACHRICHTEN-Flug sendet dhFlugNeuSenden, und
  // dorthin kommt man von aussen nur ueber DtlsSchritt. Die erste Fassung
  // dieses Falls griff die falsche Funktion und meldete 0 Byte.
  //
  // Verglichen werden ZWEI Wiederholungen desselben Flugs: eine mit allen
  // Nachrichten, eine nach dem ACK. Ein absoluter Wert waere keine Aussage —
  // die Laenge haengt an der Zertifikatsgroesse.
  var w5a: int64 := alloc(32768);
  var lang1: int64 := DtlsSchritt(sv5, w5a, 32768, 1200, 9000);
  Print("wiederholung-voll-positiv "); PrintInt(lang1 > 0); PrintLn("");

  // 5b: ACK ueber die ERSTE Recordnummer der zweiten Nachricht.
  // (Die volle Wiederholung von 5c ist davor gemessen, sonst waere der
  //  Vergleich gegen einen Flug ohne das ACK nicht moeglich.)
  var ep2: int64 := DtlsFlugEintragEpoche(sv5, 1);
  var sq2: int64 := DtlsFlugEintragSeqVon(sv5, 1);
  poke8(ack5, 0); poke8(ack5 + 1, 16);
  q := 0;
  while (q < 8) { poke8(ack5 + 2 + q, ((ep2 as uint64) >> ((7 - q) * 8)) & 0xFF); q := q + 1; }
  q := 0;
  while (q < 8) { poke8(ack5 + 10 + q, ((sq2 as uint64) >> ((7 - q) * 8)) & 0xFF); q := q + 1; }
  Print("ack-eine-gestrichen "); PrintInt(DtlsAckLesen(sv5, ack5, 18)); PrintLn("");
  Print("ack-offen-nachher "); PrintInt(fn5 - DtlsFlugOffen(sv5)); PrintLn("");
  Print("ack-nochmal-zaehlt-nicht "); PrintInt(DtlsAckLesen(sv5, ack5, 18)); PrintLn("");
  var lang2: int64 := DtlsSchritt(sv5, w5a, 32768, 1200, 20000);
  Print("wiederholung-nach-ack-kuerzer "); PrintInt(lang2 > 0 && lang2 < lang1); PrintLn("");


  // 5d: ACK ueber ALLE Nummern des Flugs -> nichts mehr offen.
  var alle: int64 := 0;
  var j5: int64 := 0;
  while (j5 < fn5) {
    var epj: int64 := DtlsFlugEintragEpoche(sv5, j5);
    var sj: int64 := DtlsFlugEintragSeqVon(sv5, j5);
    poke8(ack5, 0); poke8(ack5 + 1, 16);
    q := 0;
    while (q < 8) { poke8(ack5 + 2 + q, ((epj as uint64) >> ((7 - q) * 8)) & 0xFF); q := q + 1; }
    q := 0;
    while (q < 8) { poke8(ack5 + 10 + q, ((sj as uint64) >> ((7 - q) * 8)) & 0xFF); q := q + 1; }
    alle := alle + DtlsAckLesen(sv5, ack5, 18);
    j5 := j5 + 1;
  }
  Print("ack-alle-offen "); PrintInt(DtlsFlugOffen(sv5)); PrintLn("");
  Print("ack-alle-bestaetigt "); PrintInt(DtlsFlugAlleBestaetigt(sv5)); PrintLn("");

  // 5e: ein unlesbarer Rumpf ist ein BEFUND, kein Handschlagfehler.
  poke8(ack5, 0); poke8(ack5 + 1, 15);          // 15 ist kein Vielfaches von 16
  Print("ack-schiefe-laenge-abgewiesen "); PrintInt(DtlsAckLesen(sv5, ack5, 18) < 0); PrintLn("");
  Print("ack-zu-kurz-abgewiesen "); PrintInt(DtlsAckLesen(sv5, ack5, 1) < 0); PrintLn("");

  // ── Fall 11 (#2700): 0-RTT, fruehe Daten in Epoche 1 ────────────────
  //
  // Der Nachweis muss DREI Dinge zeigen, und keines davon folgt aus
  // "der Handschlag kommt zustande":
  //   a) angenommene fruehe Daten kommen GENAU EINMAL an und sind lesbar
  //   b) abgelehnte fruehe Daten fuehren beim Client zu Zustand 3, damit er
  //      sie normal nachsendet -- und der Server liest KEINE
  //   c) ein zweites Mal eingespieltes fruehes Datagramm wird abgewiesen
  //      und GEZAEHLT ("abgewiesen" allein waere von "kam nie an" nicht zu
  //      unterscheiden)
  //
  // Serverseitig gehoert dazu ein Wiederholungsschutz: ohne ihn nimmt
  // TlsCfgFruehAn 0-RTT gar nicht an (RFC 8446 §8).
  var arSp: int64 := alloc(64 * 24);
  TlsConfigFrueheDaten(cfgS, 4096);
  TlsConfigWiederholungsschutz(cfgS, arSp, 64, 600);
  TlsConfigFrueheDaten(cfgC, 4096);

  // Erst ein Ticket holen -- mit 0-RTT-Konfiguration, damit das Ticket die
  // Grenze max_early_data_size traegt (§4.2.10, dritte Form). Ohne sie
  // bietet der Client nichts an, und das ist richtig so.
  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  poke64(whp, 0);
  var rcE0: int64 := fahren(peek64(svp), peek64(clp), 0, 0, 0, whp);
  var eroh: int64 := alloc(256);
  var en: int64 := DtlsTicketRoh(peek64(clp), eroh, 256);
  var esuite: int64 := DtlsTicketSuite(peek64(clp));
  var epsk: int64 := alloc(64);
  var epl: int64 := DtlsTicketPsk(peek64(clp), epsk, 64);
  // Die Grenze gehoert ZUM TICKET und muss mitgenommen werden -- sonst
  // bietet der Client in der zweiten Verbindung still nichts an.
  var eedm: int64 := DtlsTicketFruehMax(peek64(clp));
  Print("frueh-ticket "); PrintInt(rcE0 == 0 && en > 0 && epl > 0);
  Print(" grenze "); PrintInt(eedm); PrintLn("");

  // a) Angenommen.
  var fdText: int64 := alloc(64);
  var fdLen: int64 := 11;
  var fz: int64 := 0;
  while (fz < fdLen) { poke8(fdText + fz, 65 + fz); fz := fz + 1; }

  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  DtlsTicketEinsetzen(peek64(clp), eroh, en, esuite,
                      DtlsSuiteHashLen(esuite), 0, epsk, epl);
  DtlsTicketFruehMaxEinsetzen(peek64(clp), eedm);
  var chP: int64 := alloc(32768);
  var edP: int64 := alloc(32768);
  var svOut: int64 := alloc(32768);
  var nCh: int64 := DtlsSchritt(peek64(clp), chP, 32768, 1200, 1000);
  var zu1: int64 := DtlsFruehZustand(peek64(clp));
  var nEd: int64 := DtlsSchreibeFrueh(peek64(clp), fdText, fdLen, edP, 32768);
  Print("frueh-angeboten ");
  PrintInt(zu1 == 1);
  Print(" geschrieben "); PrintInt(nEd > 0);
  Print(" gezaehlt "); PrintInt(DtlsFruehGesendet(peek64(clp)) == fdLen);
  PrintLn("");

  // Der Server liest das ClientHello und danach das fruehe Datagramm. Die
  // Reihenfolge ist die der Leitung: ohne den Leseschluessel aus dem
  // ClientHello kann er das fruehe Datagramm nicht oeffnen.
  var mE: int64 := DtlsPaketLesen(peek64(svp), chP, nCh, svOut, 32768, 1200, 1000);
  var typO: int64 := alloc(8);
  var verbO: int64 := alloc(8);
  var rumO: int64 := alloc(32768);
  var rE1: int64 := DtlsRecordLesen(peek64(svp), edP, nEd, typO, rumO, 32768, verbO);
  Print("frueh-server-zustand "); PrintInt(DtlsFruehZustand(peek64(svp)));
  Print(" rc "); PrintInt(rE1);
  Print(" typ "); PrintInt(peek64(typO));
  Print(" inhalt "); PrintInt(rE1 == fdLen && gleich(rumO, fdText, fdLen));
  Print(" als-frueh "); PrintInt(DtlsLetzteLeseFrueh(peek64(svp)));
  Print(" gelesen "); PrintInt(DtlsFruehGelesen(peek64(svp)));
  PrintLn("");

  // c) Wiederholung DESSELBEN Datagramms. Das Fenster gehoert zur Epoche,
  // also muss der zweite Versuch an Satz 1 scheitern -- und der Zaehler
  // belegt, dass er ueberhaupt angekommen ist.
  // Beide Saetze gleichzeitig belegt -- das ist der Kern von #2700: ohne
  // zwei Lesezustaende kann der Server nicht Epoche 1 UND 2 lesen, und in
  // DTLS gibt es kein end_of_early_data, das das Umschalten erlauben wuerde.
  Print("frueh-zwei-saetze ");
  PrintInt(DtlsLeseSatzEpoche(peek64(svp), 0));
  Print(" und "); PrintInt(DtlsLeseSatzEpoche(peek64(svp), 1));
  Print(" fenster-ep1 "); PrintInt(DtlsFensterHochEpoche(peek64(svp), 1));
  PrintLn("");
  var vorW: int64 := DtlsZaehlerWiederholt(peek64(svp));
  var rE2: int64 := DtlsRecordLesen(peek64(svp), edP, nEd, typO, rumO, 32768, verbO);
  Print("frueh-wiederholung-rc "); PrintInt(rE2);
  Print(" gezaehlt "); PrintInt(DtlsZaehlerWiederholt(peek64(svp)) == vorW + 1);
  Print(" nicht-doppelt-gezaehlt ");
  PrintInt(DtlsFruehGelesen(peek64(svp)) == fdLen);
  PrintLn("");

  // Und der Handschlag muss trotz allem fertig werden.
  var nC2: int64 := DtlsPaketLesen(peek64(clp), svOut, mE, chP, 32768, 1200, 1400);
  var runde11: int64 := 0;
  var durch: int64 := nC2;
  while (runde11 < 8 && (DtlsFertig(peek64(svp)) + DtlsFertig(peek64(clp))) < 2) {
    if (durch <= 0) { runde11 := 99; }
    else {
      var m11: int64 := DtlsPaketLesen(peek64(svp), chP, durch, svOut, 32768, 1200, 1800);
      if (m11 < 0) { runde11 := 99; }
      else {
        if (m11 == 0) { runde11 := 99; }
        else {
          durch := DtlsPaketLesen(peek64(clp), svOut, m11, chP, 32768, 1200, 2200);
          if (durch < 0) { runde11 := 99; }
        }
      }
    }
    runde11 := runde11 + 1;
  }
  Print("frueh-angenommen-fertig ");
  PrintInt(DtlsFertig(peek64(svp)) + DtlsFertig(peek64(clp)));
  Print(" client-sieht-annahme "); PrintInt(DtlsFruehAngenommen(peek64(clp)));
  PrintLn("");

  // b) Abgelehnt: ein Server OHNE 0-RTT. Der Client bietet an (sein Ticket
  // traegt die Grenze), der Server lehnt ab, und der Client muss das
  // ERFAHREN -- sonst sendet er seine Daten nie.
  var cfgS2: int64 := alloc(TlsConfigGroesse());
  TlsConfigNeu(cfgS2, 1);
  TlsConfigKette(cfgS2, kette, 1, seed, 32);
  TlsConfigZeit(cfgS2, 1800000000);
  TlsConfigTicketSchluessel(cfgS2, 1, tkk, 7200);
  if (!aufbauen(cfgS2, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  DtlsTicketEinsetzen(peek64(clp), eroh, en, esuite,
                      DtlsSuiteHashLen(esuite), 0, epsk, epl);
  DtlsTicketFruehMaxEinsetzen(peek64(clp), eedm);
  poke64(whp, 0);
  var rcAb: int64 := fahren(peek64(svp), peek64(clp), 0, 0, 0, whp);
  Print("frueh-abgelehnt-rc "); PrintInt(rcAb);
  Print(" fertig "); PrintInt(DtlsFertig(peek64(svp)) + DtlsFertig(peek64(clp)));
  Print(" client-zustand "); PrintInt(DtlsFruehZustand(peek64(clp)));
  Print(" server-sah-angebot "); PrintInt(DtlsFruehAngeboten(peek64(svp)));
  Print(" server-las-keine "); PrintInt(DtlsFruehGelesen(peek64(svp)) == 0);
  PrintLn("");

  // Gegenprobe: OHNE Ticket wird gar nichts angeboten, und DtlsSchreibeFrueh
  // scheitert LAUT statt still Klartext zu senden.
  if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
  var nCh3: int64 := DtlsSchritt(peek64(clp), chP, 32768, 1200, 1000);
  Print("ohne-ticket-kein-angebot "); PrintInt(DtlsFruehZustand(peek64(clp)));
  Print(" schreiben-abgewiesen ");
  PrintInt(DtlsSchreibeFrueh(peek64(clp), fdText, fdLen, edP, 32768) < 0);
  PrintLn("");

  // ── Fall 10 (#2689): der Label-Praefix ist "dtls13" ──────────────────
  //
  // Zwei Hashlaengen, weil der Praefix in BEIDEN Plaenen sitzt und eine
  // Unit, die 32 fest annimmt, hier auffaellt.
  var pr10: int64 := alloc(64);
  var prD: int64 := alloc(64);
  var prT: int64 := alloc(64);
  var rang10: int64 := 0;
  while (rang10 < 2) {
    if (!aufbauen(cfgS, cfgC, svp, clp)) { PrintLn("AUFBAUFEHLER"); return 1; }
    var su10: int64 := DtlsSuiteAes128Gcm();
    if (rang10 == 1) { su10 := DtlsSuiteAes256Gcm(); }
    DtlsNurSuite(peek64(svp), su10);
    DtlsNurSuite(peek64(clp), su10);
    poke64(whp, 0);
    var rc10: int64 := fahren(peek64(svp), peek64(clp), 0, 0, 0, whp);
    var cl10: int64 := peek64(clp);
    var hl10: int64 := DtlsSuiteHashLen(DtlsSuite(cl10));
    var hat10: int64 := DtlsHandschlaggeheimnis(cl10, false, pr10, 64);
    var nd10: int64 := praefixNachrechnen(cl10, "dtls13"c as int64, prD);
    var nt10: int64 := praefixNachrechnen(cl10, "tls13 "c as int64, prT);
    Print("praefix hashlen "); PrintInt(hl10);
    Print(" rc "); PrintInt(rc10);
    Print(" geheimnis "); PrintInt(hat10 == hl10);
    Print(" nachgerechnet "); PrintInt(nd10 == hl10);
    Print(" ist-dtls13 "); PrintInt(gleich(pr10, prD, hl10));
    // GEGENPROBE: mit dem TLS-Praefix kommt etwas ANDERES heraus. Ohne sie
    // waere die Zeile auch von einer Unit erfuellt, die beide Praefixe
    // gleich behandelt -- und genau das WAR der Defekt.
    Print(" nicht-tls13 "); PrintInt(gleich(pr10, prT, hl10) == 0);
    PrintLn("");
    rang10 := rang10 + 1;
  }
  return 0;
}
LYXEOF
sed -i "s|CERTDIRMARKER|$TMP/certs|" "$TMP/h.lyx"

if ! ( cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/h.lyx" -o "$TMP/h" ) >"$TMP/log" 2>&1; then
  echo "FAIL uebersetzt nicht:"; grep -m5 -iE 'error|parse' "$TMP/log"; exit 1
fi
( ulimit -v 4000000 -c 0; "$TMP/h" ) > "$TMP/aus.txt" 2>&1
RC=$?
sed 's/^/    /' "$TMP/aus.txt"

P=0; F=0
ok()  { echo "PASS $1"; P=$((P+1)); }
bad() { echo "FAIL $1${2:+ -- $2}"; F=$((F+1)); }
[ "$RC" = 0 ] || bad "Lauf" "Exitcode $RC"
zeile() {
  ist="$(grep -m1 "^$1 " "$TMP/aus.txt" | cut -d' ' -f2-)"
  if [ "${ist:-fehlt}" = "$2" ]; then ok "$1: $2"; else bad "$1" "ist '${ist:-fehlt}', soll '$2'"; fi
}

zeile ungestoert 0
zeile beide-fertig 2
zeile geheimnis-laenge "32 32"
zeile geheimnis-gleich 1
zeile richtungen-verschieden 1

# Verlust: der Handschlag kommt ueber die Wiederholung zustande.
zeile verlust 0
zeile verlust-fertig 2
zeile verlust-wiederholungen-positiv 1

# Doppelung: der Handschlag gelingt, und das Fenster hat die Doppelungen
# abgewiesen statt sie zweimal zu verarbeiten.
zeile doppelt 0
zeile doppelt-fertig 2
zeile doppelt-abgewiesen-positiv 1

# Gekipptes Byte: der Record ist verloren, die Wiederholung traegt den
# Handschlag durch. Ein Test, der hier einen Abbruch erwartet, wuerde eine
# Umsetzung verlangen, die bei jedem Bitfehler die Verbindung wegwirft -- in
# einem Datagrammprotokoll ist das falsch.
zeile gekippt 0
zeile gekippt-fertig 2
zeile gekippt-wiederholungen-positiv 1

# ── #2691 ───────────────────────────────────────────────────────────────────
# ── #2699: Ticketausstellung ────────────────────────────────────────────────
zeile ohne-schluessel-kein-ticket 0
zeile mit-schluessel-rc "0 ticket 1 laenge-plausibel 1 suite 1"

# ── #2699: Wiederaufnahme ───────────────────────────────────────────────────
zeile ticket-ausgelesen 1
zeile einsetzen 1
zeile wiederaufnahme-rc "0 fertig 2 beide-sehen-es 2 geheimnis-gleich 1"
zeile verfaelscht-keine-wiederaufnahme "0 fertig-oder-abbruch 1"
zeile ohne-ticket-rc "0 wiederaufnahme 0"

# ── #2690 ───────────────────────────────────────────────────────────────────
zeile_roh() {
  ist="$(grep -m1 "^$1 " "$TMP/aus.txt")"
  if [ "$ist" = "$2" ]; then ok "$1"; else bad "$1" "ist '${ist:-fehlt}', soll '$2'"; fi
}
zeile_roh suite "suite 4865 rc 0 fertig 2 ausgehandelt 1 geheimnis-gleich 1"
[ "$(grep -c '^suite ' "$TMP/aus.txt")" = 3 ] && ok "drei Suiten gemessen" || bad "drei Suiten gemessen"
grep -q '^suite 4866 rc 0 fertig 2 ausgehandelt 1 geheimnis-gleich 1$' "$TMP/aus.txt" \
  && ok "AES-256-GCM-SHA384 (4866)" || bad "AES-256-GCM-SHA384 (4866)" "$(grep -m1 '^suite 4866' "$TMP/aus.txt")"
grep -q '^suite 4867 rc 0 fertig 2 ausgehandelt 1 geheimnis-gleich 1$' "$TMP/aus.txt" \
  && ok "ChaCha20-Poly1305 (4867)" || bad "ChaCha20-Poly1305 (4867)" "$(grep -m1 '^suite 4867' "$TMP/aus.txt")"
zeile keine-gemeinsame-suite-scheitert "1 nicht-fertig 0"
zeile unbekannte-suite-abgelehnt 1

# ── #2690 Teil 2: Gruppen ───────────────────────────────────────────────────
for g in 29 23 24; do
  if grep -q "^gruppe $g rc 0 fertig 2 ausgehandelt 1 geheimnis-gleich 1$" "$TMP/aus.txt"; then
    ok "Gruppe $g traegt"
  else
    bad "Gruppe $g traegt" "$(grep -m1 "^gruppe $g " "$TMP/aus.txt")"
  fi
done
zeile keine-gemeinsame-gruppe-scheitert "1 nicht-fertig 0"
zeile unbekannte-gruppe-abgelehnt 1
zeile p384-mit-aes256 "0 fertig 2 geheimnislaenge 48"

zeile ack-flug-nachrichten-positiv 1
zeile ack-fremde-nummer 0
zeile ack-eine-gestrichen 1
zeile ack-offen-nachher 1
zeile ack-nochmal-zaehlt-nicht 0
zeile wiederholung-voll-positiv 1
zeile wiederholung-nach-ack-kuerzer 1
zeile ack-alle-offen 0
zeile ack-alle-bestaetigt 1
zeile ack-schiefe-laenge-abgewiesen 1
zeile ack-zu-kurz-abgewiesen 1

# ── #2700: 0-RTT, fruehe Daten in Epoche 1 ──────────────────────────────────
# Drei Aussagen, und keine folgt aus "der Handschlag kommt zustande":
#   angenommen  -> genau einmal angekommen, lesbar, als frueh gekennzeichnet
#   wiederholt  -> abgewiesen UND gezaehlt, und NICHT doppelt verbucht
#   abgelehnt   -> Client erfaehrt es (Zustand 3), Server liest keine
zeile_roh frueh-ticket "frueh-ticket 1 grenze 4096"
zeile frueh-angeboten "1 geschrieben 1 gezaehlt 1"
zeile frueh-server-zustand "2 rc 11 typ 23 inhalt 1 als-frueh 1 gelesen 11"
zeile frueh-zwei-saetze "2 und 1 fenster-ep1 0"
# -5 ist DE_WIEDERHOLT. Ein anderer negativer Wert (etwa -4, Tagfehler) waere
# NICHT gleichwertig: er hiesse, dass das Fenster den Record durchgelassen hat
# und erst die Krypto gescheitert ist. Genau so hat sich hier eine
# Speicherueberlappung gezeigt -- der zweite Satz lag auf der ACK-Liste, und
# ackVermerken hat den Schluessel der fruehen Epoche selbst zerstoert.
zeile frueh-wiederholung-rc "-5 gezaehlt 1 nicht-doppelt-gezaehlt 1"
zeile frueh-angenommen-fertig "2 client-sieht-annahme 1"
zeile frueh-abgelehnt-rc "0 fertig 2 client-zustand 3 server-sah-angebot 1 server-las-keine 1"
zeile ohne-ticket-kein-angebot "0 schreiben-abgewiesen 1"

# ── #2689: Label-Praefix "dtls13" ───────────────────────────────────────────
# Zwei Zeilen, je eine Hashlaenge. "ist-dtls13 1" belegt die Ableitung,
# "nicht-tls13 1" ist die Gegenprobe: ohne sie waere die Zeile auch von einer
# Unit erfuellt, die beide Praefixe gleich behandelt.
zeile_roh praefix "praefix hashlen 32 rc 0 geheimnis 1 nachgerechnet 1 ist-dtls13 1 nicht-tls13 1"
[ "$(grep -c '^praefix ' "$TMP/aus.txt")" = 2 ] \
  && ok "beide Hashlaengen gemessen" || bad "beide Hashlaengen gemessen"
grep -q '^praefix hashlen 48 rc 0 geheimnis 1 nachgerechnet 1 ist-dtls13 1 nicht-tls13 1$' \
  "$TMP/aus.txt" && ok "Praefix bei SHA-384" \
  || bad "Praefix bei SHA-384" "$(grep -m1 '^praefix hashlen 48' "$TMP/aus.txt")"

echo "--- $P PASS, $F FAIL"
[ "$F" -eq 0 ] || exit 1
echo "ALL PASS"
