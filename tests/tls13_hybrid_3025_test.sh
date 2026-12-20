#!/usr/bin/env bash
# tests/tls13_hybrid_3025_test.sh — #3025: X25519MLKEM768 (0x11EC).
# Ohne Netz: Codepoint und Anteilslaenge am ClientHello-Byteabbild, beide
# Seiten in Gruppe 4588 samt Datenaustausch, Gegenproben (klassisch ohne
# 0x11EC, keine gemeinsame Gruppe, HRR, kaputter Kapselungsschluessel).
# Die Interop gegen OpenSSL steht in tls13_interop_openssl_test.sh.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/certs"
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

cat > "$TMP/h.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.alloc;
import std.fs;
import std.crypto.der;
import std.net.tls13;

fn ladeDer(pfad: pchar, label: pchar, derOut: int64): int64 {
  var pem: int64 := alloc(8192);
  var n: int64 := ReadFile(pfad, pem as pchar, 8191);
  if (n <= 0) { return -1; }
  return PemDekodiere(pem, n, label as int64, StrLen(label), derOut, 4096);
}

var gCfgS: int64 := 0;
var gCfgC: int64 := 0;

// Position der vier Byte a b c d in den ersten n Byte, sonst -1.
fn suche(p: int64, n: int64, a: int64, b: int64, c: int64, d: int64): int64 {
  var i: int64 := 0;
  while (i + 4 <= n) {
    if ((peek8(p+i) & 255) == a && (peek8(p+i+1) & 255) == b
        && (peek8(p+i+2) & 255) == c && (peek8(p+i+3) & 255) == d) { return i; }
    i := i + 1;
  }
  return -1;
}

// kaputt=1: erster Koeffizient des ML-KEM-Schluessels auf 0xFFF.
fn lauf(name: pchar, mS: int64, mC: int64, kaputt: int64): int64 {
  TlsConfigGruppen(gCfgS, mS);
  TlsConfigGruppen(gCfgC, mC);
  var sv: int64 := TlsNeu(gCfgS);
  var cl: int64 := TlsNeu(gCfgC);
  var puf: int64 := alloc(32768);
  var erg: int64 := -98;
  var chNr: int64 := 0;
  var chZahl: int64 := 0;      // gesendete ClientHellos: 2 heisst HRR
  var runden: int64 := 0;
  while (runden < 40 && erg == -98) {
    var rcC: int64 := TlsSchritt(cl);
    if (rcC < 0) { erg := rcC; }
    var n: int64 := TlsAusgabe(cl, puf, 32768);
    var r: int64 := 0;
    while (r + 6 <= n) {
      if ((peek8(puf+r) & 255) == 22 && (peek8(puf+r+5) & 255) == 1) { chZahl := chZahl + 1; }
      r := r + 5 + (peek8(puf+r+3) & 255) * 256 + (peek8(puf+r+4) & 255);
    }
    if (n > 0 && chNr == 0) {
      // 0x11EC, Anteilslaenge 1216 = 0x04C0
      var at: int64 := suche(puf, n, 0x11, 0xEC, 0x04, 0xC0);
      Print(name); Print(" ch-anteil-11ec "); PrintInt(at >= 0); PrintLn("");
      if (kaputt == 1 && at >= 0) { poke8(puf+at+4, 0xFF); poke8(puf+at+5, 0x0F); }
      chNr := 1;
    }
    if (n > 0) { TlsFuetter(sv, puf, n); }
    var rcS: int64 := TlsSchritt(sv);
    if (rcS < 0 && erg == -98) { erg := rcS; }
    var m: int64 := TlsAusgabe(sv, puf, 32768);
    if (m > 0 && erg == -98) { TlsFuetter(cl, puf, m); }
    if (erg == -98 && TlsFertig(cl) && TlsFertig(sv)) { erg := 0; }
    if (erg == -98 && n == 0 && m == 0) { erg := -99; }
    runden := runden + 1;
  }
  Print(name); Print(" rc "); PrintInt(erg);
  if (erg == 0) {
    Print(" gruppe "); PrintInt(TlsGruppe(cl)); Print(" "); PrintInt(TlsGruppe(sv));
    var t: pchar := "hallo hybrid"c;
    TlsSchreibe(cl, t as int64, 12);
    var k: int64 := TlsAusgabe(cl, puf, 32768);
    TlsFuetter(sv, puf, k);
    var ein: int64 := alloc(64);
    var g: int64 := TlsLese(sv, ein, 64);
    var gleich: int64 := 0;
    if (g == 12 && (peek8(ein) & 255) == 104 && (peek8(ein+11) & 255) == 100) { gleich := 1; }
    Print(" daten "); PrintInt(gleich);
    Print(" ch "); PrintInt(chZahl);
  }
  PrintLn("");
  TlsFrei(sv); TlsFrei(cl);
  return erg;
}

fn main(): int64 {
  var basis: pchar := "CERTDIRMARKER"c;
  var dCa: int64 := alloc(4096);  var lCa := ladeDer(StrConcat(basis, "/tlsca.pem"c), "CERTIFICATE"c, dCa);
  var dSrv: int64 := alloc(4096); var lSrv := ladeDer(StrConcat(basis, "/tlssrv.pem"c), "CERTIFICATE"c, dSrv);
  var dSk: int64 := alloc(4096);  var lSk := ladeDer(StrConcat(basis, "/tlssrvkey.pem"c), "PRIVATE KEY"c, dSk);
  if (lCa <= 0 || lSrv <= 0 || lSk <= 0) { PrintLn("LADEFEHLER"); return 1; }
  var kette: int64 := alloc(16); poke64(kette, dSrv); poke64(kette + 8, lSrv);
  var trust: int64 := alloc(16); poke64(trust, dCa);  poke64(trust + 8, lCa);
  gCfgS := alloc(TlsConfigGroesse());
  gCfgC := alloc(TlsConfigGroesse());
  var host: pchar := "nexus.example"c;
  TlsConfigNeu(gCfgS, 1);
  TlsConfigKette(gCfgS, kette, 1, dSk, lSk);
  TlsConfigZeit(gCfgS, 1800000000);
  TlsConfigNeu(gCfgC, 2);
  TlsConfigTrust(gCfgC, trust, 1);
  TlsConfigHost(gCfgC, host as int64, StrLen(host));
  TlsConfigZeit(gCfgC, 1800000000);
  var h: int64 := TlsGruppeX25519MLKEM768();
  var x: int64 := TlsGruppeX25519();
  lauf("vorgabe"c, 0, 0, 0);
  lauf("nur-hybrid"c, h, h, 0);
  lauf("klassisch"c, x, x, 0);
  lauf("server-klassisch"c, x, 0, 0);
  lauf("ohne-gemeinsame"c, x, h, 0);
  lauf("hrr-p256"c, TlsGruppeSecp256r1(), 0, 0);
  lauf("ek-kaputt"c, 0, 0, 1);
  return 0;
}
LYXEOF
sed -i "s|CERTDIRMARKER|$TMP/certs|" "$TMP/h.lyx"
if ! ( cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/h.lyx" -o "$TMP/h" ) >"$TMP/log" 2>&1; then
  echo "FAIL uebersetzt nicht: $(grep -m1 -i error "$TMP/log")"; exit 1
fi
( ulimit -v 4000000 -c 0; timeout 60 "$TMP/h" ) > "$TMP/aus" 2>&1
echo "rc=$?"; cat "$TMP/aus"
PASS=0; FAIL=0
pruefe() { if grep -qx "$1" "$TMP/aus"; then PASS=$((PASS+1)); else echo "FAIL fehlt: $1"; FAIL=$((FAIL+1)); fi; }
pruefe "vorgabe ch-anteil-11ec 1"
pruefe "vorgabe rc 0 gruppe 4588 4588 daten 1 ch 1"
pruefe "nur-hybrid rc 0 gruppe 4588 4588 daten 1 ch 1"
pruefe "klassisch ch-anteil-11ec 0"
pruefe "klassisch rc 0 gruppe 29 29 daten 1 ch 1"
pruefe "server-klassisch rc 0 gruppe 29 29 daten 1 ch 1"
pruefe "ohne-gemeinsame rc -4"
pruefe "hrr-p256 rc 0 gruppe 23 23 daten 1 ch 2"
pruefe "ek-kaputt rc -19"
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
