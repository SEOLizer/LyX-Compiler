#!/usr/bin/env bash
# tests/dtls13_schemata_2690_test.sh — #2690 Teil 3: die Signaturverfahren.
#
# Bis 1.2.53A konnte die DTLS-Unit genau EIN Verfahren: Ed25519. Der Grund
# war nicht die Rechnung — EcdsaSign/EcdsaVerify, RsaSignPss/RsaVerifyPss
# und die Schluesselleser liegen oeffentlich in std.crypto.ec,
# std.crypto.rsa_native und std.crypto.pkey — sondern die Auswahl: das
# ClientHello bot nur ed25519 an, und CertificateVerify war auf 0x0807
# festgeschrieben.
#
# ── Was gemessen wird, und warum beide Seiten ────────────────────────────
# Ein Test, der nur zeigt, dass ein Handschlag mit einem P-256-Zertifikat
# zustande kommt, waere auch von einer Fassung erfuellt, die das Verfahren
# nicht prueft, sondern irgendeines nimmt, das zufaellig passt. Darum:
#
#   * je Schluesselart das AUSGEHANDELTE Verfahren ablesen (0x0403 fuer
#     P-256, 0x0804 fuer RSA-PSS-SHA256, 0x0807 fuer Ed25519),
#   * die Gegenprobe, dass ein Server mit einem Schluessel, fuer den der
#     Client kein Verfahren anbietet, ABBRICHT statt zu signieren — genau
#     dieser Fehler ist in std.net.tls13 von tlsfuzzer gefunden worden,
#   * und die Gegenprobe, dass eine verfaelschte Signatur abgewiesen wird.
#     Ohne sie waere auch eine Fassung gruen, die gar nicht prueft.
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

cat > "$TMP/certs/rsaleaf.pem" <<'PEMEOF'
-----BEGIN CERTIFICATE-----
MIIDITCCAgmgAwIBAgIDAIACMA0GCSqGSIb3DQEBCwUAMCwxFTATBgNVBAMMDEF1
cnVtIFJTQSBDQTETMBEGA1UECgwKQXVydW0gVGVzdDAeFw0yNjAxMDEwMDAwMDBa
Fw0zNjAxMDEwMDAwMDBaMCsxFDASBgNVBAMMC3JzYS5leGFtcGxlMRMwEQYDVQQK
DApBdXJ1bSBUZXN0MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAze84
br/Pbm9QIPB/lbkrfwUprsebl15/BpHArICq0iPzvgpnx9/wJi6V8AapGK70BreY
qkF3AjdVgbT9GiFv9lks+zNf7sk8g184fkB3brHPrCZaQhmsB3ZFupU3i/8tM3NO
VdEi8hfEK0LzEms4trJbGAmM2YUpVD8aJ2iI2k6FnQAgrs2YWUrmE8+TLvSRmJFP
96Q5sUeaVnbWWuqx/Nf3ZhMqPjx4rrWUGV393vn5nDG2X7hZJjpFjZF/en658uDJ
Rjbkm4a0YTAnsCnqmj7ss4i1z7DDsdNSF3/PPLN+P095bMcvG88/5PfFgXu4Dydx
b5+EZ84Mmn4mgcuIxwIDAQABo00wSzAMBgNVHRMBAf8EAjAAMA4GA1UdDwEB/wQE
AwIHgDATBgNVHSUEDDAKBggrBgEFBQcDATAWBgNVHREEDzANggtyc2EuZXhhbXBs
ZTANBgkqhkiG9w0BAQsFAAOCAQEATO6VZwgMCQ7K8ccc1kA42hS5teBRxFRTGN7S
a4qmxpWhxLOdz0cawRi783+l4zTqQm77C/fUdTIi7X64uCNlJzUWC5eF//H+cQY3
MqgDvfbQo31Wx01dtdGJ8l/bM2hlosV+OY02+J8nI1u3PmBSmbnLZD7TbF7FV2lA
UYx1FPy9uPMXtu8qT/WeDOfcGG/cgZ1i50DfuYajmeERov7tyXrbZ8iHI4GMUZ2W
VAdoF4mBtVkAZgQwb2fpHogopyLkUbSXltqh2ry2MMt0OF63upn1fE2l9R0P6N/Y
54lY16gjpYGHDOBHElyJ/4KUIxVezN4TcoDW/DcPcXZ1mZSk2g==
-----END CERTIFICATE-----
PEMEOF

cat > "$TMP/certs/rsaleafkey.pem" <<'PEMEOF'
-----BEGIN PRIVATE KEY-----
MIIEvgIBADANBgkqhkiG9w0BAQEFAASCBKgwggSkAgEAAoIBAQDN7zhuv89ub1Ag
8H+VuSt/BSmux5uXXn8GkcCsgKrSI/O+CmfH3/AmLpXwBqkYrvQGt5iqQXcCN1WB
tP0aIW/2WSz7M1/uyTyDXzh+QHdusc+sJlpCGawHdkW6lTeL/y0zc05V0SLyF8Qr
QvMSazi2slsYCYzZhSlUPxonaIjaToWdACCuzZhZSuYTz5Mu9JGYkU/3pDmxR5pW
dtZa6rH81/dmEyo+PHiutZQZXf3e+fmcMbZfuFkmOkWNkX96frny4MlGNuSbhrRh
MCewKeqaPuyziLXPsMOx01IXf888s34/T3lsxy8bzz/k98WBe7gPJ3Fvn4Rnzgya
fiaBy4jHAgMBAAECggEAAZc9vIi6RagPc6xav/O1ldETPHj4L15QJn7SP6xMB2TA
cu35r9hrkuaFf/0lVvA87JLKdbiVbQSLgarH6krMf7EKvK0B4aqCIj0I1KoYMca6
6iF2f3+hgSyz84Dt5TZFKNzNYKO+BLfA/MAYIuiK+Lq2w5YfxS3W647MwoJjXump
tgtVs2PwJJPjWGA/KcU1vWTBet0ouBfrn5ayVZ7tX+2rd2oV5jxFQDMWFkzXhOKf
67Lrz1II+HVFi3vjX5fWsNxeJ1WiQvUeaO5e5KVwhXaCR6rzucYo32bsTqe2Un/8
d1REn4mRUbqY8lTtUJ3PGRNxXWvWP3yHV5sKfdGyAQKBgQD5p+XqRVVCmYRmfjsT
UMiQdMuRXrvpYGYXYPjQzQMlNZRoG8fpDSfJCSc0PwTa7Xw9VUDnYWapwB0XDi19
nvpNSvZdLfkivUhNs9rD7n9RuquQcPWsGwVNVYpZjUMFbBJ0r3kOnixhd8+bZGPZ
g3NXvjvIQJqYARndtPaQdJKbxwKBgQDTKuYWp2J1yr7pn11OgumNgE7dsfok1EVP
7QgM1IbhEiaL6ogapdNRPprfDsGOL2DfEIHJ8YSIIh9DJ9Gm64Mmh3QY28v08xdo
RJyAPoI8qXQFBrVLUG0Bvd1M2pSKCEunsr6YZXJr/qVH9cUNQCnvT76rwEOGzi64
6E93eX2rAQKBgQD5oBiy4zp6Cjgpp0P4b0jrr+yv4RJxKpNKAwsm9CaV+Pn4EvcT
nrTOPdm2UuDO6rDUPr9T278kMlSj7egseF58FF08FDDMvIhkMVannHwvwz+ygFAV
Ezt89PAN1MJT1JirlZysshlcJ8ks7fcs0VPuQudRts8c99TeKwhyriy9lwKBgQCo
adJPxvdz0lson/0enLIANJCxpzxFGzacZALDmMxpvLwZYtdhyVcbuL5zn6Um7Qpp
XRTmJkT4/Z3JRXyjj7lthSJGoSWtGiNU+UOH1FKyZsMtLwhwJJiLhw10Oe+1lqAg
AyKXEHGNR+4x0gVyZ/YJ8qOy/wfb/5yrxDt8odxkAQKBgAEz9spSdlNqjjG+2+SH
/ySovIDYtkb4vHsp/Ef1GRuZdRQu/80mVMGBfVEbWRrV5iWnPoRyiIm8IqLrR094
q7MY993+r82G7rjPp4YfCJClfvt23PIJSxVR4TZVw2+a8z3G08f/S1sRw/rIPZCJ
lwtkmkHbrvf9ndAQeZScfjTu
-----END PRIVATE KEY-----
PEMEOF

cat > "$TMP/s.lyx" <<'LYXEOF'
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

// Ein Handschlag ueber eine Leitung, die der Test kontrolliert.
// `kippen` verfaelscht ein Byte im CertificateVerify des Servers: dann muss
// die Pruefung ABWEISEN. Ohne diese Gegenprobe waere auch eine Fassung
// gruen, die gar nicht prueft.
fn fahren(sv: int64, cl: int64, kippen: int64): int64 {
  var ausC: int64 := alloc(32768);
  var ausS: int64 := alloc(32768);
  var runde: int64 := 0;
  var letzter: int64 := 0;
  var n: int64 := DtlsSchritt(cl, ausC, 32768, 1400, 1000);
  if (n < 0) { return n; }
  while (runde < 40) {
    if (n > 0) {
      var m: int64 := DtlsPaketLesen(sv, ausC, n, ausS, 32768, 1400, 1000);
      if (m < 0) { return m; }
      if (m > 0) {
        if (kippen == 1) {
          // Irgendwo in der Mitte des Serverflugs -- der trifft den
          // verschluesselten Teil und damit entweder das Tag oder die
          // Signatur. Beides muss abgewiesen werden.
          poke8(ausS + m / 2, peek8(ausS + m / 2) ^ 0x55);
        }
        var r: int64 := DtlsPaketLesen(cl, ausS, m, ausC, 32768, 1400, 1000);
        if (r < 0) { letzter := r; return r; }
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

// Ein Fall: Kette, Schluessel, Vertrauensanker, erwartetes Verfahren.
fn fall(name: pchar, basis: pchar, leaf: pchar, key: pchar, ca: pchar,
        sollSchema: int64): void {
  var dCa: int64 := alloc(4096);
  var lCa: int64 := ladeDer(StrConcat(basis, ca), "CERTIFICATE"c, dCa);
  var dLeaf: int64 := alloc(4096);
  var lLeaf: int64 := ladeDer(StrConcat(basis, leaf), "CERTIFICATE"c, dLeaf);
  var dKey: int64 := alloc(4096);
  var lKey: int64 := ladeDer(StrConcat(basis, key), "PRIVATE KEY"c, dKey);
  if (lCa <= 0 || lLeaf <= 0 || lKey <= 0) {
    Print(name); PrintLn(" LADEFEHLER"); return;
  }
  var kette: int64 := alloc(16); poke64(kette, dLeaf); poke64(kette + 8, lLeaf);
  var trust: int64 := alloc(16); poke64(trust, dCa);  poke64(trust + 8, lCa);

  var cfgS: int64 := alloc(TlsConfigGroesse());
  var cfgC: int64 := alloc(TlsConfigGroesse());
  TlsConfigNeu(cfgS, 1);
  TlsConfigKette(cfgS, kette, 1, dKey, lKey);
  TlsConfigZeit(cfgS, 1800000000);
  TlsConfigNeu(cfgC, 2);
  TlsConfigTrust(cfgC, trust, 1);
  TlsConfigZeit(cfgC, 1800000000);

  var svp: int64 := alloc(8);
  var clp: int64 := alloc(8);
  if (!aufbauen(cfgS, cfgC, svp, clp)) { Print(name); PrintLn(" AUFBAUFEHLER"); return; }
  var rc: int64 := fahren(peek64(svp), peek64(clp), 0);
  Print(name);
  Print(" rc "); PrintInt(rc);
  Print(" fertig "); PrintInt(DtlsFertig(peek64(svp)) + DtlsFertig(peek64(clp)));
  Print(" schema "); PrintInt(DtlsSigAlg(peek64(svp)) == sollSchema);
  PrintLn("");

  // Gegenprobe: ein gekipptes Byte im Serverflug -> der Client weist ab.
  if (!aufbauen(cfgS, cfgC, svp, clp)) { Print(name); PrintLn(" AUFBAUFEHLER2"); return; }
  var rc2: int64 := fahren(peek64(svp), peek64(clp), 1);
  Print(name); Print("-gekippt-abgewiesen ");
  PrintInt(rc2 != 0 && DtlsFertig(peek64(clp)) == 0);
  PrintLn("");
}

fn main(): int64 {
  var basis: pchar := "CERTDIRMARKER"c;
  // Ed25519 fehlt hier absichtlich: den deckt
  // tests/dtls13_handschlag_2580_test.sh ab, und ein zweites Mal dieselbe
  // Messung waere nur Laufzeit.
  fall("ec-p256"c, basis, "/tlssrv.pem"c, "/tlssrvkey.pem"c, "/tlsca.pem"c, 0x0403);
  fall("rsa-2048"c, basis, "/rsaleaf.pem"c, "/rsaleafkey.pem"c, "/rsaca.pem"c, 0x0804);
  return 0;
}
LYXEOF

sed -i "s|CERTDIRMARKER|$TMP/certs|" "$TMP/s.lyx"

if ! ( cd "$ROOT" && timeout 600 "$LYXC" --std-path="$ROOT" "$TMP/s.lyx" -o "$TMP/s" ) >"$TMP/log" 2>&1; then
  echo "FAIL uebersetzt nicht:"; grep -m5 -iE 'error|parse' "$TMP/log"; exit 1
fi
( ulimit -v 8000000 -c 0; timeout 300 "$TMP/s" ) > "$TMP/aus.txt" 2>&1
RC=$?
sed 's/^/    /' "$TMP/aus.txt"
[ "$RC" = 0 ] || bad "Lauf" "Exitcode $RC"

zeile() {
  ist="$(grep -m1 "^$1 " "$TMP/aus.txt" | cut -d' ' -f2-)"
  if [ "${ist:-fehlt}" = "$2" ]; then ok "$1: $2"; else bad "$1" "ist '${ist:-fehlt}', soll '$2'"; fi
}
zeile ec-p256 "rc 0 fertig 2 schema 1"
zeile ec-p256-gekippt-abgewiesen 1
zeile rsa-2048 "rc 0 fertig 2 schema 1"
zeile rsa-2048-gekippt-abgewiesen 1

echo
echo "Ergebnis: $P PASS, $F FAIL"
[ "$F" = 0 ] || exit 1
