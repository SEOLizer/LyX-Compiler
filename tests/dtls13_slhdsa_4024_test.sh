#!/usr/bin/env bash
# tests/dtls13_slhdsa_4024_test.sh -- #4024: Anwendungsdaten ueber
# DtlsSchreibe/DtlsPaketLesen/DtlsLese und SLH-DSA-SHA2-128s/-256s in
# DTLS 1.3 (beide Richtungen, mTLS). Die Zertifikate erzeugt openssl; ohne
# SLH-DSA darin werden die SLH-Faelle laut uebersprungen.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
P=0; F=0
ok()  { echo "PASS $1"; P=$((P+1)); }
bad() { echo "FAIL $1${2:+ -- $2}"; F=$((F+1)); }

cat > "$TMP/p.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.string;
import std.alloc;
import std.fs;
import std.crypto.der;
import std.crypto.x509;
import std.net.dtls13;
import std.net.tls_config;

fn lade(dir: pchar, name: pchar, label: pchar, derOut: int64): int64 {
  var pem: int64 := alloc(131072);
  var n: int64 := ReadFile(StrConcat(dir, name), pem as pchar, 131071);
  if (n <= 0) { return 0 - 1; }
  return PemDekodiere(pem, n, label as int64, StrLen(label), derOut, 65536);
}

fn fahren(sv: int64, cl: int64, ausC: int64, ausS: int64): int64 {
  var n: int64 := DtlsSchritt(cl, ausC, 262144, 1400, 1000);
  var runde: int64 := 0;
  while (runde < 20 && n > 0) {
    var m: int64 := DtlsPaketLesen(sv, ausC, n, ausS, 262144, 1400, 1000);
    if (m < 0) { return m; }
    n := 0;
    if (m > 0) { n := DtlsPaketLesen(cl, ausS, m, ausC, 262144, 1400, 1000); }
    if (n < 0) { return n; }
    if (DtlsFertig(sv) == 1 && DtlsFertig(cl) == 1 && n == 0) { return 0; }
    runde := runde + 1;
  }
  if (DtlsFertig(sv) == 1 && DtlsFertig(cl) == 1) { return 0; }
  return 0 - 99;
}

fn gleich(a: int64, b: int64, n: int64): bool {
  var i: int64 := 0;
  while (i < n) { if (peek8(a + i) != peek8(b + i)) { return false; } i += 1; }
  return true;
}

fn daten(sv: int64, cl: int64, buf: int64, ein: int64, aus: int64): void {
  var i: int64 := 0;
  while (i < 16384) { poke8(ein + i, (i * 7 + 3) & 0xFF); i += 1; }
  // zwei Records in EINEM Eingabeblock: Grenzen bleiben erhalten
  var n1: int64 := DtlsSchreibe(cl, ein, 100, buf, 65536);
  var n2: int64 := DtlsSchreibe(cl, ein + 100, 16383 - 100, buf + n1, 65536 - n1);
  Print("geschrieben "); PrintInt(n1 > 100 && n2 > 16000); PrintLn("");
  DtlsPaketLesen(sv, buf, n1 + n2, aus, 65536, 1400, 2000);
  Print("zu-klein "); PrintInt(DtlsLese(sv, aus, 99)); PrintLn("");
  var a: int64 := DtlsLese(sv, aus, 65536);
  Print("erstes "); PrintInt(a); Print(" "); PrintInt(gleich(aus, ein, a)); PrintLn("");
  var b: int64 := DtlsLese(sv, aus, 65536);
  Print("zweites "); PrintInt(b); Print(" "); PrintInt(gleich(aus, ein + 100, b)); PrintLn("");
  Print("leer "); PrintInt(DtlsLese(sv, aus, 65536)); PrintLn("");
  // Rueckrichtung
  var m: int64 := DtlsSchreibe(sv, ein, 5, buf, 65536);
  DtlsPaketLesen(cl, buf, m, aus, 65536, 1400, 2000);
  a := DtlsLese(cl, aus, 65536);
  Print("zurueck "); PrintInt(a); Print(" "); PrintInt(gleich(aus, ein, a)); PrintLn("");
  // derselbe Record noch einmal: Wiederholungsschutz
  DtlsPaketLesen(cl, buf, m, aus, 65536, 1400, 2000);
  Print("wiederholt "); PrintInt(DtlsLese(cl, aus, 65536)); PrintLn("");
  // Klartextrecord vom Typ 23 (Einschleusung): darf nicht ankommen
  poke8(buf, 23); poke8(buf + 1, 0xFE); poke8(buf + 2, 0xFD);
  i := 3;
  while (i < 11) { poke8(buf + i, 0); i += 1; }
  poke8(buf + 10, 99); poke8(buf + 11, 0); poke8(buf + 12, 4);
  DtlsPaketLesen(sv, buf, 17, aus, 65536, 1400, 2000);
  Print("klartext "); PrintInt(DtlsLese(sv, aus, 65536)); PrintLn("");
  // voll: verworfen wird GEZAEHLT
  var k: int64 := 0;
  while (k < 3) {
    m := DtlsSchreibe(cl, ein, 16000, buf, 65536);
    DtlsPaketLesen(sv, buf, m, aus, 65536, 1400, 2000);
    k += 1;
  }
  Print("verworfen "); PrintInt(DtlsLeseVerworfen(sv)); PrintLn("");
}

// Aufruf: p <verzeichnis> <schema|0> <mtls 0|1> <daten 0|1>
fn main(): int64 {
  var dir: pchar := GetArg(1) as pchar;
  var schema: int64 := StrToInt(GetArg(2) as pchar);
  var mtls: int64 := StrToInt(GetArg(3) as pchar);
  var dCa: int64 := alloc(65536); var lCa: int64 := lade(dir, "/ca.pem"c, "CERTIFICATE"c, dCa);
  var dLf: int64 := alloc(65536); var lLf: int64 := lade(dir, "/leaf.pem"c, "CERTIFICATE"c, dLf);
  var dSk: int64 := alloc(65536); var lSk: int64 := lade(dir, "/leafkey.pem"c, "PRIVATE KEY"c, dSk);
  if (lCa <= 0 || lLf <= 0 || lSk <= 0) { PrintLn("LADEFEHLER"); return 1; }
  var kette: int64 := alloc(16); poke64(kette, dLf); poke64(kette + 8, lLf);
  var trust: int64 := alloc(16); poke64(trust, dCa); poke64(trust + 8, lCa);
  var sigs: int64 := alloc(16); poke64(sigs, schema); poke64(sigs + 8, 0x0403);
  var cfgS: int64 := alloc(TlsConfigGroesse());
  var cfgC: int64 := alloc(TlsConfigGroesse());
  TlsConfigNeu(cfgS, 1);
  TlsConfigKette(cfgS, kette, 1, dSk, lSk);
  TlsConfigZeit(cfgS, 1800000000);
  TlsConfigNeu(cfgC, 2);
  TlsConfigTrust(cfgC, trust, 1);
  TlsConfigZeit(cfgC, 1800000000);
  if (mtls == 1) {
    TlsConfigTrust(cfgS, trust, 1); TlsConfigClientAuth(cfgS, 2);
    TlsConfigKette(cfgC, kette, 1, dSk, lSk);
  }
  if (schema != 0) {
    if (!TlsConfigSignaturVerfahren(cfgS, sigs, 2)) { PrintLn("LISTE"); return 1; }
    if (!TlsConfigSignaturVerfahren(cfgC, sigs, 2)) { PrintLn("LISTE"); return 1; }
  }
  var sv: int64 := DtlsHandschlagNeu(cfgS, 1);
  var cl: int64 := DtlsHandschlagNeu(cfgC, 2);
  if (sv == 0 || cl == 0) { PrintLn("AUFBAU"); return 1; }
  var ausC: int64 := alloc(262144);
  var ausS: int64 := alloc(262144);
  Print("vorher "); PrintInt(DtlsSchreibe(cl, ausC, 4, ausS, 100)); PrintLn("");
  var rc: int64 := fahren(sv, cl, ausC, ausS);
  Print("handschlag "); PrintInt(rc); Print(" schema "); PrintInt(DtlsSigAlg(sv)); PrintLn("");
  if (rc == 0 && StrToInt(GetArg(4) as pchar) == 1) {
    daten(sv, cl, alloc(65536), alloc(16384), alloc(65536));
  }
  return 0;
}
LYXEOF
if ! ( cd "$ROOT" && timeout 600 "$LYXC" --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/p" ) >"$TMP/log" 2>&1; then
  echo "FAIL uebersetzt nicht:"; grep -m5 -iE 'error|parse' "$TMP/log"; exit 1
fi

# pki <verzeichnis> <openssl-Verfahren...>
pki() {
  local d="$1"; shift
  mkdir -p "$d"
  printf 'basicConstraints=CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth,clientAuth\n' > "$d/ext"
  openssl req -x509 -newkey "$@" -nodes -keyout "$d/cakey.pem" -out "$d/ca.pem" -days 3650 \
    -not_before 20260101000000Z -not_after 20360101000000Z \
    -subj "/CN=CA" -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null &&
  openssl req -newkey "$@" -nodes -keyout "$d/leafkey.pem" -out "$d/leaf.csr" -subj "/CN=leaf.example" 2>/dev/null &&
  openssl x509 -req -in "$d/leaf.csr" -CA "$d/ca.pem" -CAkey "$d/cakey.pem" -CAcreateserial \
    -not_before 20260101000000Z -not_after 20360101000000Z -extfile "$d/ext" -out "$d/leaf.pem" 2>/dev/null
}
lauf() { ( ulimit -v 4000000 -c 0; timeout "${FRIST:-120}" "$TMP/p" "$@" ) > "$TMP/aus.txt" 2>&1; RC=$?; }
zeile() {
  local ist; ist="$(grep -m1 "^$2 " "$TMP/aus.txt" | cut -d' ' -f2-)"
  if [ "${ist:-fehlt}" = "$3" ]; then ok "$1 $2: $3"; else bad "$1 $2" "ist '${ist:-fehlt}', soll '$3' (rc $RC)"; fi
}

pki "$TMP/ec" ec -pkeyopt ec_paramgen_curve:P-256 || { echo "FAIL openssl ec"; exit 1; }
lauf "$TMP/ec" 0 0 1
zeile daten handschlag "0 schema 1027"
zeile daten vorher "-13"
zeile daten geschrieben 1
zeile daten zu-klein "-7"
zeile daten erstes "100 1"
zeile daten zweites "16283 1"
zeile daten leer 0
zeile daten zurueck "5 1"
zeile daten wiederholt 0
zeile daten klartext 0
zeile daten verworfen 1

if openssl list -signature-algorithms 2>/dev/null | grep -ci 'SLH-DSA-SHA2-256s' >/dev/null; then
  # 128s steht in der Vorgabe (schema 0), 256s nur in der eigenen Liste.
  pki "$TMP/s128" SLH-DSA-SHA2-128s || { echo "FAIL openssl 128s"; exit 1; }
  FRIST=600
  lauf "$TMP/s128" 0 1 0
  zeile slh128-mtls handschlag "0 schema 2321"
  pki "$TMP/s256" SLH-DSA-SHA2-256s || { echo "FAIL openssl 256s"; exit 1; }
  lauf "$TMP/s256" 2325 1 0
  zeile slh256-mtls handschlag "0 schema 2325"
  # Ohne 0x0915 in der Liste gibt es kein gemeinsames Verfahren.
  lauf "$TMP/s256" 0 0 0
  zeile slh256-ohne-liste handschlag "-11 schema 0"
  # Falscher privater Schluessel: die Signaturpruefung MUSS abweisen.
  pki "$TMP/f" SLH-DSA-SHA2-128s || exit 1
  cp "$TMP/f/leafkey.pem" "$TMP/s128/leafkey.pem"
  lauf "$TMP/s128" 0 0 0
  zeile slh128-falscher-schluessel handschlag "-4 schema 2321"
else
  echo "SKIP: openssl ohne SLH-DSA, SLH-Faelle NICHT gemessen"
fi

echo; echo "Ergebnis: $P PASS, $F FAIL"
[ "$F" = 0 ] || exit 1
