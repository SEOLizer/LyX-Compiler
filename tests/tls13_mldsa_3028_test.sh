#!/usr/bin/env bash
# tests/tls13_mldsa_3028_test.sh — #3028: ML-DSA/SLH-DSA in X.509 und
# CertificateVerify, gegen OpenSSL >= 3.5 in beide Richtungen. Die Ketten
# erzeugt openssl zur Laufzeit; wir erzeugen keine Zertifikate.
#   - ML-DSA-44/65/87: unser Server <-> s_client, unser Client <-> s_server
#     (mit Client-Zertifikat: beide Richtungen von CertificateVerify)
#   - fremde Wurzel wird abgewiesen (-6)
#   - SLH-DSA-SHA2-128s/256s: Kette prueft, ein gekipptes Bit nicht
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
if ! openssl list -signature-algorithms 2>/dev/null | grep >/dev/null -ci 'ML-DSA-65'; then
  echo "SKIP openssl ohne ML-DSA ($(openssl version 2>/dev/null))"; exit 0
fi
TMP="$(mktemp -d)"; trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$TMP"' EXIT

cat > "$TMP/p.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.string;
import std.alloc;
import std.fs;
import std.net.socket;
import std.crypto.der;
import std.crypto.x509;
import std.net.tls13;

fn lade(dir: pchar, name: pchar, label: pchar, derOut: int64): int64 {
  var pem: int64 := alloc(131072);
  var n: int64 := ReadFile(StrConcat(dir, name), pem as pchar, 131071);
  if (n <= 0) { return -1; }
  return PemDekodiere(pem, n, label as int64, StrLen(label), derOut, 65536);
}

// Aufruf: p <s|c|v> <port> <verzeichnis> <unix-zeit> [mtls]
fn main(): int64 {
  var rolle: int64 := StrCharAt(GetArg(1) as pchar, 0);
  var port: int64 := StrToInt(GetArg(2) as pchar);
  var dir: pchar := GetArg(3) as pchar;
  var jetzt: int64 := StrToInt(GetArg(4) as pchar);
  var mtls: int64 := 0;
  if (GetArgC() > 5) { mtls := 1; }
  var dCa: int64 := alloc(65536); var lCa := lade(dir, "/ca.pem"c, "CERTIFICATE"c, dCa);
  var dLf: int64 := alloc(65536); var lLf := lade(dir, "/leaf.pem"c, "CERTIFICATE"c, dLf);
  if (lCa <= 0 || lLf <= 0) { PrintLn("LADEFEHLER"); return 1; }
  var kette: int64 := alloc(32);
  poke64(kette, dLf); poke64(kette + 8, lLf);
  poke64(kette + 16, dCa); poke64(kette + 24, lCa);
  var trust: int64 := alloc(16); poke64(trust, dCa); poke64(trust + 8, lCa);
  var host: pchar := "pq.example"c;

  if (rolle == 118) {       // 'v': nur die Kette
    var rc: int64 := X509PruefeKette(kette, 1, trust, 1, host as int64, StrLen(host), jetzt, 1);
    Print("kette "); PrintInt(rc); PrintLn("");
    // Ein Bit in der Signatur des Blattes (letztes Byte) kippen.
    poke8(dLf + lLf - 1, peek8(dLf + lLf - 1) ^ 1);
    rc := X509PruefeKette(kette, 1, trust, 1, host as int64, StrLen(host), jetzt, 1);
    Print("gekippt "); PrintInt(rc != 0); PrintLn("");
    return 0;
  }

  var dSk: int64 := alloc(65536); var lSk := lade(dir, "/leafkey.pem"c, "PRIVATE KEY"c, dSk);
  if (lSk <= 0) { PrintLn("LADEFEHLER"); return 1; }
  var cfg: int64 := alloc(TlsConfigGroesse());
  var conn: TCPConn;
  if (rolle == 115) {
    TlsConfigNeu(cfg, 1);
    TlsConfigKette(cfg, kette, 2, dSk, lSk);
    if (mtls > 0) { TlsConfigTrust(cfg, trust, 1); TlsConfigClientAuth(cfg, 2); }
    TlsConfigZeit(cfg, jetzt);
    var l: TCPListener := TCPListenerNew();
    TCPListenerSetReuseAddr(l);
    if (TCPListenerBindTo(l, 0, port) != 0) { PrintLn("BINDFEHLER"); return 1; }
    TCPListenerListen(l, 4);
    PrintLn("bereit");
    conn := TCPListenerAccept(l);
  } else {
    TlsConfigNeu(cfg, 2);
    TlsConfigTrust(cfg, trust, 1);
    TlsConfigHost(cfg, host as int64, StrLen(host));
    if (mtls > 0) { TlsConfigKette(cfg, kette, 2, dSk, lSk); }
    TlsConfigZeit(cfg, jetzt);
    conn := TCPConnect(0x7F000001, port);
  }
  var c: int64 := TlsNeu(cfg);
  var puf: int64 := alloc(32768);
  var runden: int64 := 0;
  while (!TlsFertig(c) && runden < 200) {
    var rc2: int64 := TlsSchritt(c);
    var m: int64 := TlsAusgabe(c, puf, 32768);
    while (m > 0) { TCPConnWrite(conn, puf as pchar, m); m := TlsAusgabe(c, puf, 32768); }
    if (rc2 < 0) { Print("FEHLER "); PrintInt(rc2); PrintLn(""); return 1; }
    if (!TlsFertig(c)) {
      var n: int64 := TCPConnRead(conn, puf as pchar, 4096);
      if (n <= 0) { PrintLn("VERBINDUNG-WEG"); return 1; }
      TlsFuetter(c, puf, n);
    }
    runden := runden + 1;
  }
  if (!TlsFertig(c)) { PrintLn("UNFERTIG"); return 1; }
  var pz: int64 := TlsPeerZertifikat(c);
  Print("fertig peer-schluesselart ");
  if (pz != 0) { PrintInt(X509KeyAlg(pz)); } else { PrintInt(0); }
  PrintLn("");

  var gruss: pchar := "gruss aus Lyx\n"c;
  if (rolle == 99) {
    TlsSchreibe(c, gruss as int64, StrLen(gruss));
    var m2: int64 := TlsAusgabe(c, puf, 32768);
    TCPConnWrite(conn, puf as pchar, m2);
  }
  var ein: int64 := alloc(4096);
  var g: int64 := 0;
  runden := 0;
  while (g <= 0 && runden < 50) {
    g := TlsLese(c, ein, 4096);
    if (g <= 0) {
      var n2: int64 := TCPConnRead(conn, puf as pchar, 4096);
      if (n2 > 0) { TlsFuetter(c, puf, n2); g := TlsLese(c, ein, 4096); }
      else { runden := 50; }
    }
    runden := runden + 1;
  }
  Print("empfangen "); PrintInt(g); PrintLn("");
  if (rolle == 115) {
    TlsSchreibe(c, gruss as int64, StrLen(gruss));
    var m3: int64 := TlsAusgabe(c, puf, 32768);
    TCPConnWrite(conn, puf as pchar, m3);
  }
  TlsSchliessen(c);
  var m4: int64 := TlsAusgabe(c, puf, 32768);
  if (m4 > 0) { TCPConnWrite(conn, puf as pchar, m4); }
  TCPConnClose(conn);
  return 0;
}
LYXEOF
if ! ( cd "$ROOT" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/p" ) >"$TMP/log" 2>&1; then
  echo "FAIL uebersetzt nicht: $(grep -m1 -i error "$TMP/log")"; exit 1
fi

# pki <verzeichnis> <verfahren>
pki() {
  mkdir -p "$1"
  printf 'basicConstraints=CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth,clientAuth\nsubjectAltName=DNS:pq.example\n' > "$1/ext"
  openssl req -x509 -newkey "$2" -nodes -keyout "$1/cakey.pem" -out "$1/ca.pem" -days 30 \
    -subj "/CN=PQ CA $2" -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null &&
  openssl req -newkey "$2" -nodes -keyout "$1/leafkey.pem" -out "$1/leaf.csr" -subj "/CN=pq.example" 2>/dev/null &&
  openssl x509 -req -in "$1/leaf.csr" -CA "$1/ca.pem" -CAkey "$1/cakey.pem" -CAcreateserial \
    -extfile "$1/ext" -days 30 -out "$1/leaf.pem" 2>/dev/null
}

PASS=0; FAIL=0
pruefe() { if [ "$2" = 1 ]; then echo "PASS $1"; PASS=$((PASS+1)); else echo "FAIL $1"; FAIL=$((FAIL+1)); fi; }
hat() { grep -q -- "$2" "$1" && echo 1 || echo 0; }
alle() { local f="$1"; shift; for m in "$@"; do grep -q -- "$m" "$f" || { sed 's/^/    /' "$f" | tail -8 >&2; echo 0; return; }; done; echo 1; }
PORT=18760
freierPort() { while ss -ltn 2>/dev/null | grep >/dev/null -c ":$PORT "; do PORT=$((PORT+1)); done; }
warteAufPort() { for _ in $(seq 200); do ss -ltn 2>/dev/null | grep >/dev/null -c ":$1 " && return 0; sleep 0.1; done; return 1; }
run() { ( ulimit -v 4000000 -c 0; timeout 60 "$TMP/p" "$@" ); }

stufe=8
for alg in ML-DSA-44 ML-DSA-65 ML-DSA-87; do
  d="$TMP/$alg"; pki "$d" "$alg" || { echo "FAIL openssl erzeugt $alg nicht"; exit 1; }
  now=$(date +%s)
  # unser Server, s_client mit Client-Zertifikat
  freierPort; p=$PORT; PORT=$((PORT+1))
  run s "$p" "$d" "$now" mtls > "$d/srv.txt" 2>&1 & sp=$!
  warteAufPort "$p"
  ( printf 'hallo\n'; sleep 3 ) | timeout 40 openssl s_client -connect "127.0.0.1:$p" -servername pq.example \
    -CAfile "$d/ca.pem" -cert "$d/leaf.pem" -cert_chain "$d/ca.pem" -key "$d/leafkey.pem" -tls1_3 -ign_eof > "$d/cli.txt" 2>&1
  wait "$sp"
  pruefe "$alg: unser Server (mTLS) gegen s_client" "$(alle "$d/srv.txt" "fertig peer-schluesselart $stufe" "empfangen 6")"
  pruefe "$alg: s_client prueft unsere Signatur und Kette" "$(alle "$d/cli.txt" "Verify return code: 0 (ok)" "gruss aus Lyx" "mldsa${alg##*-}")"

  # unser Client (mTLS) gegen s_server
  freierPort; p=$PORT; PORT=$((PORT+1))
  openssl s_server -accept "$p" -cert "$d/leaf.pem" -cert_chain "$d/ca.pem" -key "$d/leafkey.pem" \
    -CAfile "$d/ca.pem" -Verify 2 -verify_return_error -tls1_3 -rev > "$d/os.txt" 2>&1 & sp=$!
  warteAufPort "$p"
  run c "$p" "$d" "$now" mtls > "$d/lyxc.txt" 2>&1
  kill "$sp" 2>/dev/null; wait "$sp" 2>/dev/null
  pruefe "$alg: unser Client (mTLS) gegen s_server" "$(alle "$d/lyxc.txt" "fertig peer-schluesselart $stufe" "empfangen 14")"
  stufe=$((stufe+1))
done

# fremde Wurzel
d="$TMP/fremd"; pki "$d" ML-DSA-65
cp "$TMP/ML-DSA-65/ca.pem" "$d/ca.pem"
freierPort; p=$PORT; PORT=$((PORT+1))
openssl s_server -accept "$p" -cert "$d/leaf.pem" -key "$d/leafkey.pem" -tls1_3 -rev > "$d/os.txt" 2>&1 & sp=$!
warteAufPort "$p"
run c "$p" "$d" "$(date +%s)" > "$d/lyxc.txt" 2>&1
kill "$sp" 2>/dev/null; wait "$sp" 2>/dev/null
pruefe "fremde Wurzel wird abgewiesen" "$(alle "$d/lyxc.txt" "FEHLER -6")"

for alg in SLH-DSA-SHA2-128s SLH-DSA-SHA2-256s; do
  d="$TMP/$alg"; pki "$d" "$alg" || { echo "FAIL openssl erzeugt $alg nicht"; exit 1; }
  run v 0 "$d" "$(date +%s)" > "$d/v.txt" 2>&1
  pruefe "$alg: Kette prueft, gekipptes Bit nicht" "$(alle "$d/v.txt" "^kette 0$" "^gekippt 1$")"
done

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
