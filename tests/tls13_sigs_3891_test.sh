#!/usr/bin/env bash
# tests/tls13_sigs_3891_test.sh -- #3891/#4024: SLH-DSA-SHA2-128s/-256s in CertificateVerify
# (0x0911) und die Rangfolge der Signaturverfahren
# (TlsConfigSignaturVerfahren). Rangfolge gegen OpenSSL; SLH-DSA gegen
# wolfSSL >= 5.9 (--enable-slhdsa), WOLFSSL_SRC = Quellbaum mit gebauten
# Beispielen. Ohne wolfSSL: nur die eigene Gegenstelle, mit lautem SKIP.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
if ! openssl list -signature-algorithms 2>/dev/null | grep >/dev/null -ci 'SLH-DSA-SHA2-128s'; then
  echo "SKIP openssl ohne SLH-DSA ($(openssl version 2>/dev/null))"; exit 0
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
import std.net.tls_config;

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
  if (GetArgC() > 5) { if (StrCharAt(GetArg(5) as pchar, 0) == 109) { mtls := 1; } }
  // 6. Argument: eigene Rangfolge, Codepunkte dezimal, durch Komma getrennt.
  var sigs: int64 := alloc(128); var sigN: int64 := 0;
  if (GetArgC() > 6) {
    var a: pchar := GetArg(6) as pchar;
    var i: int64 := 0; var v: int64 := 0;
    while (i <= StrLen(a)) {
      var ch: int64 := StrCharAt(a, i);
      if (ch >= 48 && ch <= 57) { v := v * 10 + ch - 48; }
      else { if (v > 0) { poke64(sigs + sigN * 8, v); sigN += 1; v := 0; } }
      i += 1;
    }
  }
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
    if (sigN > 0 && !TlsConfigSignaturVerfahren(cfg, sigs, sigN)) { PrintLn("LISTE-ABGEWIESEN"); return 1; }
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
    if (sigN > 0 && !TlsConfigSignaturVerfahren(cfg, sigs, sigN)) { PrintLn("LISTE-ABGEWIESEN"); return 1; }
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
PORT=18860
freierPort() { while ss -ltn 2>/dev/null | grep >/dev/null -c ":$PORT "; do PORT=$((PORT+1)); done; }
warteAufPort() { for _ in $(seq 200); do ss -ltn 2>/dev/null | grep >/dev/null -c ":$1 " && return 0; sleep 0.1; done; return 1; }
run() { ( ulimit -v 4000000 -c 0; timeout "${LAUF_FRIST:-60}" "$TMP/p" "$@" ); }


# openssl-Signaturdigest, den s_client fuer den Server nennt
digest() { grep -o 'Peer signing digest: [A-Z0-9]*' "$1" | awk '{print $4}'; }
srv_ssl() { # sigs (lyx) -> s_client-Protokoll in $d/cli.txt
  freierPort; p=$PORT; PORT=$((PORT+1))
  run s "$p" "$d" "$(date +%s)" x "$1" > "$d/srv.txt" 2>&1 & sp=$!
  warteAufPort "$p"
  ( printf 'hallo\n'; sleep 2 ) | timeout 40 openssl s_client -connect "127.0.0.1:$p" -servername pq.example \
    -CAfile "$d/ca.pem" -tls1_3 ${2:-} -ign_eof > "$d/cli.txt" 2>&1
  wait "$sp"
}

# ── Rangfolge: RSA-Schluessel, drei PSS-Verfahren ────────────────────────
# #4053: RSA-4096 signiert 512 Byte; die alte Schranke 480 brach den Handschlag ab.
d="$TMP/rsa4096"; pki "$d" "rsa:4096" || { echo "FAIL openssl rsa4096"; exit 1; }
srv_ssl ""
pruefe "RSA-4096: Server signiert, Handschlag steht" "$([ "$(digest "$d/cli.txt")" = SHA256 ] && echo 1 || echo 0)"

d="$TMP/rsa"; pki "$d" "rsa:2048" || { echo "FAIL openssl rsa"; exit 1; }
srv_ssl ""
pruefe "Vorgabe: Server signiert mit SHA256" "$([ "$(digest "$d/cli.txt")" = SHA256 ] && echo 1 || echo 0)"
srv_ssl "2054,2052"
pruefe "Rangfolge 0806,0804: Server signiert mit SHA512" "$([ "$(digest "$d/cli.txt")" = SHA512 ] && echo 1 || echo 0)"
srv_ssl "2053"
pruefe "Liste nur 0805: SHA384" "$([ "$(digest "$d/cli.txt")" = SHA384 ] && echo 1 || echo 0)"
srv_ssl "1027"
pruefe "Liste ohne Verfahren des Schluessels: Handschlag scheitert" "$(alle "$d/srv.txt" "FEHLER")"
srv_ssl "2052,9999"
pruefe "unbekannter Codepunkt wird abgewiesen" "$(alle "$d/srv.txt" "LISTE-ABGEWIESEN")"
srv_ssl "2052,2052"
pruefe "Dublette wird abgewiesen" "$(alle "$d/srv.txt" "LISTE-ABGEWIESEN")"

# unser Client: seine Liste steht im ClientHello und wird beim Pruefen erzwungen
cli() { # s_server-sigalgs, lyx-sigs
  freierPort; p=$PORT; PORT=$((PORT+1))
  openssl s_server -accept "$p" -cert "$d/leaf.pem" -cert_chain "$d/ca.pem" -key "$d/leafkey.pem" \
    -tls1_3 -rev $1 > "$d/os.txt" 2>&1 & sp=$!
  warteAufPort "$p"
  run c "$p" "$d" "$(date +%s)" x "$2" > "$d/lyxc.txt" 2>&1
  kill "$sp" 2>/dev/null; wait "$sp" 2>/dev/null
}
cli "" "2054,2052"
pruefe "Client-Liste 0806 zuerst: Server waehlt nach eigener Liste, Handschlag steht" "$(alle "$d/lyxc.txt" "empfangen 14")"
cli "-sigalgs rsa_pss_rsae_sha256" "2054"
pruefe "Client-Liste ohne das Verfahren des Servers: kein Handschlag" "$([ "$(hat "$d/lyxc.txt" "empfangen")" = 0 ] && echo 1 || echo 0)"

# mTLS: die Liste in unserem CertificateRequest bestimmt das Verfahren des Clients
freierPort; p=$PORT; PORT=$((PORT+1))
run s "$p" "$d" "$(date +%s)" mtls "2053" > "$d/srv.txt" 2>&1 & sp=$!
warteAufPort "$p"
( printf 'hallo\n'; sleep 2 ) | timeout 40 openssl s_client -connect "127.0.0.1:$p" -CAfile "$d/ca.pem" \
  -cert "$d/leaf.pem" -cert_chain "$d/ca.pem" -key "$d/leafkey.pem" -tls1_3 -ign_eof -msg -trace > "$d/cli.txt" 2>&1
wait "$sp"
pruefe "mTLS: s_client signiert mit dem verlangten 0805" "$(alle "$d/srv.txt" "fertig" "empfangen 6")"
pruefe "mTLS: CertificateRequest nennt nur 0805" "$(alle "$d/cli.txt" "rsa_pss_rsae_sha384 (0x0805)")"

# ── SLH-DSA ──────────────────────────────────────────────────────────────
# SLH-DSA-128s signiert je Seite sekundenlang; unter Last reichen 60 s nicht
LAUF_FRIST=400
d="$TMP/slh"; pki "$d" SLH-DSA-SHA2-128s || { echo "FAIL openssl slh"; exit 1; }
now=$(date +%s)
freierPort; p=$PORT; PORT=$((PORT+1))
run s "$p" "$d" "$now" mtls > "$d/srv.txt" 2>&1 & sp=$!
warteAufPort "$p"
run c "$p" "$d" "$now" mtls > "$d/lyxc.txt" 2>&1
wait "$sp"
pruefe "SLH-DSA lyx<->lyx mit mTLS" "$(alle "$d/lyxc.txt" "fertig peer-schluesselart 11" "empfangen 14")"
pruefe "SLH-DSA Server sieht das Client-Zertifikat" "$(alle "$d/srv.txt" "fertig peer-schluesselart 11")"

# Falscher privater Schluessel: die Pruefung MUSS abweisen.
pki "$TMP/slhf" SLH-DSA-SHA2-128s || { echo "FAIL openssl slh"; exit 1; }
mkdir -p "$TMP/slhx"; cp "$d"/*.pem "$TMP/slhx/"; cp "$TMP/slhf/leafkey.pem" "$TMP/slhx/"
freierPort; p=$PORT; PORT=$((PORT+1))
run s "$p" "$TMP/slhx" "$now" x > "$d/srv.txt" 2>&1 & sp=$!
warteAufPort "$p"
run c "$p" "$d" "$now" x > "$d/lyxc.txt" 2>&1
wait "$sp"
pruefe "SLH-DSA mit falschem Serverschluessel: Client weist ab" "$([ "$(hat "$d/lyxc.txt" "FEHLER")" = 1 ] && [ "$(hat "$d/lyxc.txt" "fertig")" = 0 ] && echo 1 || echo 0)"

# -256s (0x0915, #4024): nur mit eigener Liste; grosse Puffer.
d="$TMP/slh256"; pki "$d" SLH-DSA-SHA2-256s || { echo "FAIL openssl slh256"; exit 1; }
now=$(date +%s)
freierPort; p=$PORT; PORT=$((PORT+1))
run s "$p" "$d" "$now" mtls 2325 > "$d/srv.txt" 2>&1 & sp=$!
warteAufPort "$p"
run c "$p" "$d" "$now" mtls 2325 > "$d/lyxc.txt" 2>&1
wait "$sp"
pruefe "SLH-DSA-256s lyx<->lyx mit mTLS" "$(alle "$d/lyxc.txt" "fertig peer-schluesselart 12" "empfangen 14")"
pruefe "SLH-DSA-256s Server sieht das Client-Zertifikat" "$(alle "$d/srv.txt" "fertig peer-schluesselart 12")"
freierPort; p=$PORT; PORT=$((PORT+1))
run s "$p" "$d" "$now" x > "$d/srv.txt" 2>&1 & sp=$!
warteAufPort "$p"
run c "$p" "$d" "$now" x > "$d/lyxc.txt" 2>&1
wait "$sp"
pruefe "SLH-DSA-256s ohne eigene Liste: kein Handschlag" "$([ "$(hat "$d/lyxc.txt" "fertig")" = 0 ] && [ "$(hat "$d/srv.txt" "FEHLER")" = 1 ] && echo 1 || echo 0)"

WS="${WOLFSSL_SRC:-}"
if [ -n "$WS" ] && [ -x "$WS/examples/server/server" ]; then
  # wolfSSL als Server, unser Client (mit Client-Zertifikat)
  freierPort; p=$PORT; PORT=$((PORT+1))
  ( cd "$WS" && timeout 60 ./examples/server/server -p "$p" -v 4 -c "$d/leaf.pem" -k "$d/leafkey.pem" -A "$d/ca.pem" ) > "$d/ws.txt" 2>&1 & sp=$!
  warteAufPort "$p"
  run c "$p" "$d" "$now" mtls > "$d/lyxc.txt" 2>&1
  wait "$sp"
  pruefe "SLH-DSA unser Client <-> wolfSSL-Server (mTLS)" "$(alle "$d/lyxc.txt" "fertig peer-schluesselart 11" "empfangen")"
  pruefe "wolfSSL-Server nimmt unsere SLH-DSA-Signatur an" "$(alle "$d/ws.txt" "TLSv1.3")"
  # unser Server, wolfSSL-Client
  freierPort; p=$PORT; PORT=$((PORT+1))
  run s "$p" "$d" "$now" mtls > "$d/srv.txt" 2>&1 & sp=$!
  warteAufPort "$p"
  ( cd "$WS" && timeout 60 ./examples/client/client -h 127.0.0.1 -p "$p" -v 4 -A "$d/ca.pem" -c "$d/leaf.pem" -k "$d/leafkey.pem" -S pq.example ) > "$d/wc.txt" 2>&1
  wait "$sp"
  pruefe "SLH-DSA unser Server <-> wolfSSL-Client (mTLS)" "$(alle "$d/srv.txt" "fertig peer-schluesselart 11")"
  pruefe "wolfSSL-Client nimmt unsere SLH-DSA-Signatur an" "$(alle "$d/wc.txt" "TLSv1.3")"
else
  echo "SKIP: SLH-DSA gegen wolfSSL NICHT gemessen (WOLFSSL_SRC nicht gesetzt)"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
