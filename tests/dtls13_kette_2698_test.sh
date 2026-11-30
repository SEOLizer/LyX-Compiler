#!/usr/bin/env bash
# tests/dtls13_kette_2698_test.sh — #2698: der DTLS-Client prueft die
# Zertifikatskette gegen seinen Vertrauensspeicher.
#
# ── Was vorher war, gemessen ──────────────────────────────────────────────
# Bis 1.2.53A vollendete der Client den Handschlag mit JEDEM Zertifikat. Der
# Vertrauensspeicher aus der Konfiguration wurde nicht gelesen;
# X509PruefeKette und TlsCfgTrust kamen in der ganzen Unit nicht vor.
# Geprueft wurde nur die Signatur im CertificateVerify — und die leistet
# jeder, der einen eigenen Schluessel hat. An der Stelle stand ein
# Kommentar, der das Gegenteil behauptete.
#
# Gemessen mit einem Client, dessen einziger Anker eine fremde CA war:
#   passender-anker  rc 0 fertig 2
#   fremder-anker    rc 0 fertig 2     <- musste scheitern
#   fremder-anker-ed rc 0 fertig 2     <- musste scheitern
#
# ── Warum beide Seiten gemessen werden ────────────────────────────────────
# Ein Test, der nur den Erfolgsfall prueft, waere von der alten Fassung
# genauso erfuellt gewesen — sie liess ja ALLES durch. Die Aussage dieses
# Tests steckt in den Faellen mit dem FREMDEN Anker; der Erfolgsfall ist nur
# da, damit nicht eine Fassung gruen wird, die pauschal alles abweist.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/certs"
P=0; F=0
ok()  { echo "PASS $1"; P=$((P+1)); }
bad() { echo "FAIL $1${2:+ -- $2}"; F=$((F+1)); }

cat > "$TMP/certs/tlsca.pem" <<'PEMEOF'
-----BEGIN CERTIFICATE-----
MIIBbzCCARSgAwIBAgICcAEwCgYIKoZIzj0EAwIwLDEVMBMGA1UEAwwMQXVydW0g
VExTIENBMRMwEQYDVQQKDApBdXJ1bSBUZXN0MB4XDTI2MDEwMTAwMDAwMFoXDTM2
MDEwMTAwMDAwMFowLDEVMBMGA1UEAwwMQXVydW0gVExTIENBMRMwEQYDVQQKDApB
dXJ1bSBUZXN0MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE3a2NfJ1/mpoyEWsT
ZrFd+TJWJE7e1cQ5xO5Zw/A9omNflfqqok62KU6XK0b8E0P915QVTMzLGBPP7499
Nia5H6MmMCQwEgYDVR0TAQH/BAgwBgEB/wIBATAOBgNVHQ8BAf8EBAMCAYYwCgYI
KoZIzj0EAwIDSQAwRgIhAJVCkdPFKLxMlKaT0gXw/hMmfQEaCgGGv6qoAKwYGMWx
AiEAo1GhCrHunvjleL0bTnKRZU+YBsxiioPZnWgeZdv31hc=
-----END CERTIFICATE-----
PEMEOF

cat > "$TMP/certs/tlssrv.pem" <<'PEMEOF'
-----BEGIN CERTIFICATE-----
MIIBmDCCAT6gAwIBAgICcAIwCgYIKoZIzj0EAwIwLDEVMBMGA1UEAwwMQXVydW0g
VExTIENBMRMwEQYDVQQKDApBdXJ1bSBUZXN0MB4XDTI2MDEwMTAwMDAwMFoXDTM2
MDEwMTAwMDAwMFowLTEWMBQGA1UEAwwNbmV4dXMuZXhhbXBsZTETMBEGA1UECgwK
QXVydW0gVGVzdDBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABHTsWypZoHC8Y+jv
DHgWXumKas5YDWOyaYhWQGjjqIRpoP8WnG5mh3+QsHMUIaIjixX63ExbD3bJW5ZK
cMWHILujTzBNMAwGA1UdEwEB/wQCMAAwDgYDVR0PAQH/BAQDAgeAMBMGA1UdJQQM
MAoGCCsGAQUFBwMBMBgGA1UdEQQRMA+CDW5leHVzLmV4YW1wbGUwCgYIKoZIzj0E
AwIDSAAwRQIgLbQ23G518d+0Qfc53GILrqRqLnKDStz4OoWM30aaBAwCIQDm5qne
WcrM+NpXO9SoDgQnNHBO4eVJQz0AMAWx5o9TLg==
-----END CERTIFICATE-----
PEMEOF

cat > "$TMP/certs/tlssrvkey.pem" <<'PEMEOF'
-----BEGIN PRIVATE KEY-----
MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgvPS7dPO8HJT+dnMm
V3fUzeQjctLlp5lQPFJtHAnu3OuhRANCAAR07FsqWaBwvGPo7wx4Fl7pimrOWA1j
smmIVkBo46iEaaD/FpxuZod/kLBzFCGiI4sV+txMWw92yVuWSnDFhyC7
-----END PRIVATE KEY-----
PEMEOF

cat > "$TMP/certs/rsaca.pem" <<'PEMEOF'
-----BEGIN CERTIFICATE-----
MIIC+zCCAeOgAwIBAgIDAIABMA0GCSqGSIb3DQEBCwUAMCwxFTATBgNVBAMMDEF1
cnVtIFJTQSBDQTETMBEGA1UECgwKQXVydW0gVGVzdDAeFw0yNjAxMDEwMDAwMDBa
Fw0zNjAxMDEwMDAwMDBaMCwxFTATBgNVBAMMDEF1cnVtIFJTQSBDQTETMBEGA1UE
CgwKQXVydW0gVGVzdDCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAMNY
L12Zbv5N0k8v3oEeQA7bpOLta/GcVQ9Y3nGTlceZ6AElTZ2KgJ36rwHGZUuy6DR9
v76AG3vRzCIgmbgRhWsKAR4W8vj2DnU/BRpsJEMY/AzSMNBQaTzdoVLTKfDwqnOk
duaHrF9PL+9kJpZiojUDgb4uCKhS5lmrjpAo3tyZyUD/Ba362O+wa6hAnhcF28pI
SFnvbTdtQuqgBiWfyK74654zk3ZP2XMvLDTyvbxFlJJRP5+x/Ne45fnTycu4BykP
+acI6WKyrVvBu5fnQDV8TDV+XdJmtwIBktnYvSYzkKvX9IvehLaneQFo1WGBmVMJ
2bgoYWEnA8XdrwPTTe0CAwEAAaMmMCQwEgYDVR0TAQH/BAgwBgEB/wIBATAOBgNV
HQ8BAf8EBAMCAYYwDQYJKoZIhvcNAQELBQADggEBAHKOVOLii1lKGodeumMSX2Ik
qU8Lljn5lEPCEGibm1T4xP5Dr+0jCb++VYIfhht/0kseKI/wOwLXP9TuquAd3lJh
k/E1wxmnipYf60PWZkc2F6A29xJA5CGcfGH3pRlRRXMNdcKT7qmHQJNQkgamC0j6
oeT/2eMgpPdbLXhrdQ9GrPOe1vq4tDATgTJrORy/X8f8bntjn91N8Nx0h48dq5/5
6icXM2m4fq+MIJb3NveTwglM/JdN0WScgg4pTxHDr2QyPlfxZ12+eaw8tZFaRu0z
4SmyCG/Mt4p2AueVOIQQHCzP/KYpf076fOrfsxZcuLuqau+rKtDjmaDnv86wzrM=
-----END CERTIFICATE-----
PEMEOF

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

cat > "$TMP/k.lyx" <<'LYXEOF'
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

// Ein Fall: Serverkette, Serverschluessel, und der Anker, den der CLIENT
// hat. Stimmen die nicht zusammen, muss der Handschlag scheitern.
fn probe(name: pchar, basis: pchar, leaf: pchar, key: pchar, anker: pchar,
         pruefen: int64): void {
  var dA: int64 := alloc(4096);
  var lA: int64 := ladeDer(StrConcat(basis, anker), "CERTIFICATE"c, dA);
  var dL: int64 := alloc(4096);
  var lL: int64 := ladeDer(StrConcat(basis, leaf), "CERTIFICATE"c, dL);
  var dK: int64 := alloc(4096);
  var lK: int64 := ladeDer(StrConcat(basis, key), "PRIVATE KEY"c, dK);
  if (lA <= 0 || lL <= 0 || lK <= 0) { Print(name); PrintLn(" LADEFEHLER"); return; }
  var kette: int64 := alloc(16); poke64(kette, dL); poke64(kette + 8, lL);
  var trust: int64 := alloc(16); poke64(trust, dA); poke64(trust + 8, lA);
  var cfgS: int64 := alloc(TlsConfigGroesse());
  var cfgC: int64 := alloc(TlsConfigGroesse());
  TlsConfigNeu(cfgS, 1);
  TlsConfigKette(cfgS, kette, 1, dK, lK);
  TlsConfigZeit(cfgS, 1800000000);
  TlsConfigNeu(cfgC, 2);
  TlsConfigTrust(cfgC, trust, 1);
  TlsConfigZeit(cfgC, 1800000000);
  TlsConfigKettePruefen(cfgC, pruefen);
  var sv: int64 := DtlsHandschlagNeu(cfgS, 1);
  var cl: int64 := DtlsHandschlagNeu(cfgC, 2);
  if (sv == 0 || cl == 0) { Print(name); PrintLn(" AUFBAUFEHLER"); return; }
  DtlsFristen(sv, 100, 800, 6);
  DtlsFristen(cl, 100, 800, 6);
  Print(name);
  Print(" rc "); PrintInt(fahren(sv, cl));
  Print(" fertig "); PrintInt(DtlsFertig(sv) + DtlsFertig(cl));
  PrintLn("");
}

fn main(): int64 {
  var basis: pchar := "CERTDIRMARKER"c;
  // Erfolgsfall: der Anker hat das Blatt ausgestellt.
  probe("passend-p256"c, basis, "/tlssrv.pem"c, "/tlssrvkey.pem"c, "/tlsca.pem"c, 1);
  probe("passend-ed"c, basis, "/edleaf.pem"c, "/edleafkey.pem"c, "/edca.pem"c, 1);
  // Die eigentliche Aussage: FREMDER Anker -> kein Handschlag.
  probe("fremd-p256"c, basis, "/tlssrv.pem"c, "/tlssrvkey.pem"c, "/rsaca.pem"c, 1);
  probe("fremd-ed"c, basis, "/edleaf.pem"c, "/edleafkey.pem"c, "/rsaca.pem"c, 1);
  // Und eine Kreuzprobe: der Ed-Anker passt nicht zum P-256-Blatt.
  probe("kreuz"c, basis, "/tlssrv.pem"c, "/tlssrvkey.pem"c, "/edca.pem"c, 1);
  // Mit ABGESCHALTETER Pruefung geht der fremde Anker durch. Das ist
  // gewollt und ausdruecklich (TlsConfigKettePruefen 0) — und der Nachweis,
  // dass der Schalter die Pruefung steuert und nicht etwas anderes den
  // Handschlag scheitern laesst.
  probe("abgeschaltet"c, basis, "/tlssrv.pem"c, "/tlssrvkey.pem"c, "/rsaca.pem"c, 0);
  return 0;
}
LYXEOF

sed -i "s|CERTDIRMARKER|$TMP/certs|" "$TMP/k.lyx"

if ! ( cd "$ROOT" && timeout 600 "$LYXC" --std-path="$ROOT" "$TMP/k.lyx" -o "$TMP/k" ) >"$TMP/log" 2>&1; then
  echo "FAIL uebersetzt nicht:"; grep -m5 -iE 'error|parse' "$TMP/log"; exit 1
fi
( ulimit -v 8000000 -c 0; timeout 300 "$TMP/k" ) > "$TMP/aus.txt" 2>&1
RC=$?
sed 's/^/    /' "$TMP/aus.txt"
[ "$RC" = 0 ] || bad "Lauf" "Exitcode $RC"

zeile() {
  ist="$(grep -m1 "^$1 " "$TMP/aus.txt" | cut -d' ' -f2-)"
  if [ "${ist:-fehlt}" = "$2" ]; then ok "$1: $2"; else bad "$1" "ist '${ist:-fehlt}', soll '$2'"; fi
}
zeile passend-p256 "rc 0 fertig 2"
zeile passend-ed   "rc 0 fertig 2"
zeile fremd-p256   "rc -12 fertig 0"
zeile fremd-ed     "rc -12 fertig 0"
zeile kreuz        "rc -12 fertig 0"
zeile abgeschaltet "rc 0 fertig 2"

echo
echo "Ergebnis: $P PASS, $F FAIL"
[ "$F" = 0 ] || exit 1
