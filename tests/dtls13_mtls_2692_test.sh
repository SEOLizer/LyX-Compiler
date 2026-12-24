#!/usr/bin/env bash
# tests/dtls13_mtls_2692_test.sh — #2692 Teil 1: das Client-Zertifikat in
# DTLS 1.3.
#
# Der Server fordert mit CertificateRequest (§4.3.2) ein Zertifikat an, der
# Client antwortet mit Certificate und CertificateVerify, und der Server
# prueft Kette und Signatur. Die Kettenpruefung ist dieselbe wie fuer die
# Serverseite (#2698), nur mit Zweck clientAuth und ohne Namensabgleich —
# ein Clientzertifikat traegt keinen Hostnamen, gegen den zu pruefen waere.
#
# ── Warum die Zertifikate hier ERZEUGT werden ────────────────────────────
# Der erste Entwurf nahm die eingebetteten Zertifikate aus
# tests/tls13_schluesselarten_test.sh. Die tragen serverAuth und KEIN
# clientAuth, und damit scheiterte jeder mTLS-Fall an der Zweckpruefung —
# richtig abgewiesen, aber am falschen Gegenstand gemessen. Erzeugt werden
# sie darum wie in tests/tls13_mtls_ablehnung_2096_test.sh, und dort steht
# auch die Gegenprobe AM ERZEUGNIS: ein Test gegen ein falsch erzeugtes
# Zertifikat wird aus dem falschen Grund gruen.
#
# ── Was gemessen wird, und warum beide Seiten ────────────────────────────
# Ein Test, der nur den gelungenen mTLS-Handschlag zeigt, waere auch von
# einer Fassung erfuellt, die das Clientzertifikat annimmt, ohne es zu
# pruefen — und von einer, die die Aufforderung als Bitte behandelt.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"

if ! command -v openssl >/dev/null 2>&1; then
  echo "SKIP openssl nicht im Pfad (Zertifikatserzeugung)"; exit 0
fi

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
C="$TMP/certs"; mkdir -p "$C"
P=0; F=0
ok()  { echo "PASS $1"; P=$((P+1)); }
bad() { echo "FAIL $1${2:+ -- $2}"; F=$((F+1)); }

# Zwei CAs: der einen vertraut der Server, die andere ist die fremde.
for ca in ca1 ca2; do
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
    -keyout "$C/$ca.key" -out "$C/$ca.pem" -days 3650 -nodes \
    -subj "/CN=Aurum DTLS Test $ca" -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" >/dev/null 2>&1
done

blatt() {   # name, ca, eku, san
  local name="$1" ca="$2" eku="$3" san="$4"
  openssl req -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
    -keyout "$C/$name.key" -out "$C/$name.csr" -nodes \
    -subj "/CN=$name.example" >/dev/null 2>&1
  openssl x509 -req -in "$C/$name.csr" -CA "$C/$ca.pem" -CAkey "$C/$ca.key" \
    -days 365 -set_serial "0x$(openssl rand -hex 8)" \
    -extfile <(printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=%s\nsubjectAltName=%s\n' "$eku" "$san") \
    -out "$C/$name.pem" >/dev/null 2>&1
}

blatt srv      ca1 serverAuth "DNS:dtls.example"
blatt cligut   ca1 clientAuth "DNS:client.example"
blatt clifremd ca2 clientAuth "DNS:client.example"
blatt clieku   ca1 serverAuth "DNS:client.example"

for f in ca1.pem ca2.pem srv.pem srv.key cligut.pem cligut.key \
         clifremd.pem clifremd.key clieku.pem clieku.key; do
  [ -s "$C/$f" ] || { echo "FAIL Zertifikatserzeugung: $f fehlt oder ist leer"; exit 1; }
done

# Gegenprobe AM ERZEUGNIS, bevor gemessen wird: traegt clieku wirklich nur
# serverAuth? Sonst ist der Fall keiner, und der Test wuerde aus dem
# falschen Grund gruen.
if ! openssl x509 -in "$C/clieku.pem" -noout -text | grep >/dev/null -c "TLS Web Server Authentication"; then
  echo "FAIL Vorbedingung: clieku.pem traegt kein serverAuth"; exit 1
fi
if openssl x509 -in "$C/clieku.pem" -noout -text | grep >/dev/null -c "TLS Web Client Authentication"; then
  echo "FAIL Vorbedingung: clieku.pem traegt clientAuth, der Fall waere keiner"; exit 1
fi
if ! openssl x509 -in "$C/cligut.pem" -noout -text | grep >/dev/null -c "TLS Web Client Authentication"; then
  echo "FAIL Vorbedingung: cligut.pem traegt kein clientAuth"; exit 1
fi
ok "Zertifikate erzeugt (clientAuth, serverAuth-only, fremde CA belegt)"

cat > "$TMP/m.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.string;
import std.alloc;
import std.fs;
import std.crypto.der;
import std.crypto.x509;
import std.net.dtls13;
import std.net.tls_config;

fn ladeDer(pfad: pchar, label: pchar, derOut: int64): int64 {
  var pem: int64 := alloc(8192);
  var n: int64 := ReadFile(pfad, pem as pchar, 8191);
  if (n <= 0) { return 0 - 1; }
  return PemDekodiere(pem, n, label as int64, StrLen(label), derOut, 4096);
}

fn fahren(sv: int64, cl: int64): int64 {
  var ausC: int64 := alloc(32768);
  var ausS: int64 := alloc(32768);
  var runde: int64 := 0;
  var n: int64 := DtlsSchritt(cl, ausC, 32768, 1400, 1000);
  if (n < 0) { return n; }
  while (runde < 40) {
    if (n > 0) {
      var m: int64 := DtlsPaketLesen(sv, ausC, n, ausS, 32768, 1400, 1000);
      if (m < 0) { return m; }
      if (m > 0) {
        var r: int64 := DtlsPaketLesen(cl, ausS, m, ausC, 32768, 1400, 1000);
        if (r < 0) { return r; }
        n := r;
      } else { n := 0; }
    } else {
      var w: int64 := DtlsSchritt(cl, ausC, 32768, 1400, 1000 + runde * 2000);
      if (w < 0) { return w; }
      n := w;
    }
    if (DtlsFertig(sv) == 1 && DtlsFertig(cl) == 1) { return 0; }
    if (n == 0) { return 0 - 99; }
    runde := runde + 1;
  }
  return 0 - 98;
}

// modus: TlsConfigClientAuth des Servers. clBlatt/clKey: die Kette des
// Clients, oder "" fuer keine.
fn probe(name: pchar, basis: pchar, modus: int64,
         clBlatt: pchar, clKey: pchar): void {
  var dCa: int64 := alloc(4096);
  var lCa: int64 := ladeDer(StrConcat(basis, "/ca1.pem"c), "CERTIFICATE"c, dCa);
  var dSrv: int64 := alloc(4096);
  var lSrv: int64 := ladeDer(StrConcat(basis, "/srv.pem"c), "CERTIFICATE"c, dSrv);
  var dSk: int64 := alloc(4096);
  var lSk: int64 := ladeDer(StrConcat(basis, "/srv.key"c), "PRIVATE KEY"c, dSk);
  if (lCa <= 0 || lSrv <= 0 || lSk <= 0) { Print(name); PrintLn(" LADEFEHLER-SRV"); return; }

  var svKette: int64 := alloc(16); poke64(svKette, dSrv); poke64(svKette + 8, lSrv);
  var anker: int64 := alloc(16);   poke64(anker, dCa);    poke64(anker + 8, lCa);

  var cfgS: int64 := alloc(TlsConfigGroesse());
  var cfgC: int64 := alloc(TlsConfigGroesse());
  TlsConfigNeu(cfgS, 1);
  TlsConfigKette(cfgS, svKette, 1, dSk, lSk);
  TlsConfigTrust(cfgS, anker, 1);
  TlsConfigClientAuth(cfgS, modus);
  TlsConfigZeit(cfgS, 1800000000);
  TlsConfigNeu(cfgC, 2);
  TlsConfigTrust(cfgC, anker, 1);
  TlsConfigZeit(cfgC, 1800000000);

  if (StrLen(clBlatt) > 0) {
    var dCl: int64 := alloc(4096);
    var lCl: int64 := ladeDer(StrConcat(basis, clBlatt), "CERTIFICATE"c, dCl);
    var dCk: int64 := alloc(4096);
    var lCk: int64 := ladeDer(StrConcat(basis, clKey), "PRIVATE KEY"c, dCk);
    if (lCl <= 0 || lCk <= 0) { Print(name); PrintLn(" LADEFEHLER-CLI"); return; }
    var clKette: int64 := alloc(16); poke64(clKette, dCl); poke64(clKette + 8, lCl);
    TlsConfigKette(cfgC, clKette, 1, dCk, lCk);
  }

  var sv: int64 := DtlsHandschlagNeu(cfgS, 1);
  var cl: int64 := DtlsHandschlagNeu(cfgC, 2);
  if (sv == 0 || cl == 0) { Print(name); PrintLn(" AUFBAUFEHLER"); return; }
  DtlsFristen(sv, 100, 800, 6);
  DtlsFristen(cl, 100, 800, 6);
  Print(name);
  Print(" rc "); PrintInt(fahren(sv, cl));
  Print(" svfertig "); PrintInt(DtlsFertig(sv));
  Print(" zert "); PrintInt(DtlsPeerZertifikatDa(sv));
  Print(" verlangt "); PrintInt(DtlsZertifikatVerlangt(cl));
  PrintLn("");
}

fn main(): int64 {
  var b: pchar := "CERTDIRMARKER"c;
  // Der tragende Fall: verlangt, Kette mit clientAuth von der bekannten CA.
  probe("verlangt-gut"c, b, 2, "/cligut.pem"c, "/cligut.key"c);
  // Verlangt, aber der Client hat keine Kette -> leeres Certificate, und
  // der Server muss ablehnen.
  probe("verlangt-ohne"c, b, 2, ""c, ""c);
  // Optional ohne Kette: Handschlag JA, Zertifikat NEIN. Dieser Fall
  // haelt die beiden Modi auseinander.
  probe("optional-ohne"c, b, 1, ""c, ""c);
  // Optional mit Kette: Handschlag JA, Zertifikat JA.
  probe("optional-gut"c, b, 1, "/cligut.pem"c, "/cligut.key"c);
  // Kette von einer CA, die der Server nicht kennt.
  probe("verlangt-fremd"c, b, 2, "/clifremd.pem"c, "/clifremd.key"c);
  // Kette von der RICHTIGEN CA, aber ohne clientAuth: die Zweckpruefung
  // muss greifen. Ohne diesen Fall waere auch eine Fassung gruen, die den
  // Zweck nicht mitprueft.
  probe("verlangt-falscher-zweck"c, b, 2, "/clieku.pem"c, "/clieku.key"c);
  // Modus 0: gar keine Aufforderung.
  probe("keine-aufforderung"c, b, 0, "/cligut.pem"c, "/cligut.key"c);
  return 0;
}
LYXEOF

sed -i "s|CERTDIRMARKER|$C|" "$TMP/m.lyx"

if ! ( cd "$ROOT" && timeout 600 "$LYXC" --std-path="$ROOT" "$TMP/m.lyx" -o "$TMP/m" ) >"$TMP/log" 2>&1; then
  echo "FAIL uebersetzt nicht:"; grep -m5 -iE 'error|parse' "$TMP/log"; exit 1
fi
( ulimit -v 8000000 -c 0; timeout 300 "$TMP/m" ) > "$TMP/aus.txt" 2>&1
RC=$?
sed 's/^/    /' "$TMP/aus.txt"
[ "$RC" = 0 ] || bad "Lauf" "Exitcode $RC"

zeile() {
  ist="$(grep -m1 "^$1 " "$TMP/aus.txt" | cut -d' ' -f2-)"
  if [ "${ist:-fehlt}" = "$2" ]; then ok "$1: $2"; else bad "$1" "ist '${ist:-fehlt}', soll '$2'"; fi
}
zeile verlangt-gut            "rc 0 svfertig 1 zert 1 verlangt 1"
zeile verlangt-ohne           "rc -12 svfertig 0 zert 0 verlangt 1"
zeile optional-ohne           "rc 0 svfertig 1 zert 0 verlangt 1"
zeile optional-gut            "rc 0 svfertig 1 zert 1 verlangt 1"
zeile verlangt-fremd          "rc -12 svfertig 0 zert 0 verlangt 1"
zeile verlangt-falscher-zweck "rc -12 svfertig 0 zert 0 verlangt 1"
zeile keine-aufforderung      "rc 0 svfertig 1 zert 0 verlangt 0"

echo
echo "Ergebnis: $P PASS, $F FAIL"
[ "$F" = 0 ] || exit 1
