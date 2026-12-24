#!/usr/bin/env bash
# tests/dtls13_pqc_3891_test.sh -- #3891: DTLS 1.3 mit X25519MLKEM768 und
# ML-DSA. Lyx <-> Lyx ueber UDP mit allen drei ML-DSA-Saetzen und mTLS;
# gegen wolfSSL (Fremdgegenstelle, beide Rollen), wenn WOLFSSL_SRC auf einen
# Quellbaum mit gebauten Beispielen zeigt (--enable-dtls13 --enable-mlkem
# --enable-mldsa --enable-curve25519). Sonst lauter SKIP fuer diesen Teil.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
if ! openssl list -signature-algorithms 2>/dev/null | grep >/dev/null -ci 'ML-DSA-65'; then
  echo "SKIP openssl ohne ML-DSA ($(openssl version 2>/dev/null))"; exit 0
fi
TMP="$(mktemp -d)"; trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$TMP"' EXIT
P=0; F=0
ok()  { echo "PASS $1"; P=$((P+1)); }
bad() { echo "FAIL $1"; F=$((F+1)); }

if ! ( cd "$ROOT" && timeout 600 "$LYXC" --std-path="$ROOT" tests/net/dtls13_peer_3891.lyx -o "$TMP/p" ) >"$TMP/log" 2>&1; then
  echo "FAIL uebersetzt nicht:"; grep -m5 -iE 'error|parse' "$TMP/log"; exit 1
fi

cert() { # verzeichnis verfahren
  mkdir -p "$TMP/$1"; ( cd "$TMP/$1" || exit 1
    printf 'basicConstraints=CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth,clientAuth\nsubjectAltName=DNS:pq.example\n' > ext
    openssl req -x509 -newkey "$2" -nodes -keyout cakey.pem -out ca.pem -days 30 -subj /CN=CA -addext keyUsage=critical,keyCertSign,cRLSign 2>/dev/null
    openssl req -newkey "$2" -nodes -keyout leafkey.pem -out leaf.csr -subj /CN=pq.example 2>/dev/null
    openssl x509 -req -in leaf.csr -CA ca.pem -CAkey cakey.pem -CAcreateserial -extfile ext -days 30 -out leaf.pem 2>/dev/null )
}
cert m44 ML-DSA-44; cert m65 ML-DSA-65; cert m87 ML-DSA-87
NOW=$(date +%s)
PORT=$((20000 + RANDOM % 20000))

# start <datei> <befehl...>: Gegenstelle im Hintergrund, bis sie lauscht
lyxserver() { local out=$1; shift; PORT=$((PORT+1)); ( ulimit -v 4000000 -c 0; timeout 60 "$TMP/p" s "$PORT" "$@" ) >"$out" 2>&1 & SRV=$!
  for _ in $(seq 50); do grep -q bereit "$out" 2>/dev/null && return 0; sleep 0.1; done; }
lyxclient() { local out=$1; shift; ( ulimit -v 4000000 -c 0; timeout 60 "$TMP/p" c "$PORT" "$@" ) >"$out" 2>&1; }

for n in 44:2308 65:2309 87:2310; do
  d=m${n%:*}; alg=${n#*:}
  lyxserver "$TMP/s" "$TMP/$d" "$NOW" 0
  lyxclient "$TMP/c" "$TMP/$d" "$NOW" 0; wait "$SRV"
  if grep -q "fertig gruppe 4588 sigalg $alg" "$TMP/s" && grep -q "fertig gruppe 4588" "$TMP/c"; then
    ok "lyx<->lyx $d: X25519MLKEM768, Signatur $alg"
  else bad "lyx<->lyx $d: $(tail -1 "$TMP/c") / $(tail -1 "$TMP/s")"; fi
done

lyxserver "$TMP/s" "$TMP/m65" "$NOW" 0 mtls
lyxclient "$TMP/c" "$TMP/m65" "$NOW" 0 mtls; wait "$SRV"
grep -q "fertig gruppe 4588 sigalg 2309 peer 1" "$TMP/s" && ok "lyx<->lyx mTLS ML-DSA-65" || bad "lyx mTLS: $(tail -1 "$TMP/s")"

grep -qE "ZU GROSS|RECORDFEHLER" "$TMP/s" "$TMP/c" && bad "Datagramm ueber 1500 Byte" || ok "kein Datagramm ueber 1500 Byte (ein Record je Datagramm)"

# Falscher privater Schluessel: CertificateVerify MUSS abgewiesen werden --
# sonst waere jeder PASS oben auch von einem Pruefer erfuellt, der alles annimmt.
cert fremd ML-DSA-65
for seite in server client; do
  mkdir -p "$TMP/x$seite"; cp "$TMP/m65"/*.pem "$TMP/x$seite/"; cp "$TMP/fremd/leafkey.pem" "$TMP/x$seite/"
done
lyxserver "$TMP/s" "$TMP/xserver" "$NOW" 0
lyxclient "$TMP/c" "$TMP/m65" "$NOW" 0; rc=$?; kill "$SRV" 2>/dev/null; wait "$SRV" 2>/dev/null
[ $rc != 0 ] && grep -q "^FEHLER" "$TMP/c" && ! grep -q fertig "$TMP/c" && ok "falscher Serverschluessel: Client weist ab ($(grep ^FEHLER "$TMP/c"))" || bad "falscher Serverschluessel angenommen: $(tail -1 "$TMP/c")"
lyxserver "$TMP/s" "$TMP/m65" "$NOW" 0 mtls
lyxclient "$TMP/c" "$TMP/xclient" "$NOW" 0 mtls; wait "$SRV"
grep -q "^FEHLER" "$TMP/s" && ! grep -q fertig "$TMP/s" && ok "falscher Clientschluessel: Server weist ab ($(grep ^FEHLER "$TMP/s"))" || bad "falscher Clientschluessel angenommen: $(tail -1 "$TMP/s")"

# Ohne Hybrid (Client auf X25519 eingeschraenkt) bleibt die klassische Gruppe.
lyxserver "$TMP/s" "$TMP/m65" "$NOW" 0
lyxclient "$TMP/c" "$TMP/m65" "$NOW" 29; wait "$SRV"
grep -q "fertig gruppe 29 " "$TMP/c" && ok "Client nur X25519: Gruppe 29" || bad "nur X25519: $(tail -1 "$TMP/c")"

W="${WOLFSSL_SRC:-}"
if [ -z "$W" ] || [ ! -x "$W/examples/server/server" ]; then
  echo "SKIP wolfSSL-Gegenstelle: WOLFSSL_SRC nicht gesetzt -- kein Fremdnachweis in diesem Lauf"
else
  wolfserver() { local out=$1; shift; PORT=$((PORT+1)); ( cd "$W" && timeout 60 ./examples/server/server -u -v 4 -p "$PORT" "$@" ) >"$out" 2>&1 & SRV=$!; sleep 0.7; }
  wolfclient() { local out=$1; shift; ( cd "$W" && timeout 40 ./examples/client/client -u -v 4 -p "$PORT" -S pq.example "$@" ) >"$out" 2>&1; }
  for d in m44 m65 m87; do
    k=(-c "$TMP/$d/leaf.pem" -k "$TMP/$d/leafkey.pem" -A "$TMP/$d/ca.pem")

    wolfserver "$TMP/ws" "${k[@]}" -d --pqc X25519MLKEM768
    lyxclient "$TMP/c" "$TMP/$d" "$NOW" 4588; wait "$SRV"
    if grep -q "fertig gruppe 4588" "$TMP/c" && grep -q "curve name is X25519MLKEM768" "$TMP/ws" && grep -q "gruss aus Lyx" "$TMP/ws"; then
      ok "lyx-Client -> wolfSSL-Server $d"
    else bad "lyx-Client -> wolfSSL $d: $(tail -1 "$TMP/c") / $(tail -3 "$TMP/ws")"; fi

    lyxserver "$TMP/s" "$TMP/$d" "$NOW" 0
    wolfclient "$TMP/wc" -A "$TMP/$d/ca.pem" -x --pqc X25519MLKEM768; rc=$?; wait "$SRV"
    if [ $rc = 0 ] && grep -q "curve name is X25519MLKEM768" "$TMP/wc" && grep -q "gruss aus Lyx" "$TMP/wc"; then
      ok "wolfSSL-Client -> lyx-Server $d (HRR, fragmentiertes ClientHello)"
    else bad "wolfSSL -> lyx $d: rc=$rc $(tail -2 "$TMP/wc") / $(tail -1 "$TMP/s")"; fi
  done
  k=(-c "$TMP/m65/leaf.pem" -k "$TMP/m65/leafkey.pem" -A "$TMP/m65/ca.pem")
  wolfserver "$TMP/ws" "${k[@]}" --pqc X25519MLKEM768
  lyxclient "$TMP/c" "$TMP/m65" "$NOW" 4588 mtls; wait "$SRV"
  grep -q "gruss aus Lyx" "$TMP/ws" && ok "mTLS: wolfSSL-Server nimmt unsere ML-DSA-Signatur" || bad "mTLS lyx->wolf: $(tail -1 "$TMP/c") / $(tail -3 "$TMP/ws")"
  lyxserver "$TMP/s" "$TMP/m65" "$NOW" 0 mtls
  wolfclient "$TMP/wc" "${k[@]}" --pqc X25519MLKEM768; rc=$?; wait "$SRV"
  grep -q "fertig gruppe 4588 .* peer 1" "$TMP/s" && [ $rc = 0 ] && ok "mTLS: lyx-Server nimmt wolfSSLs ML-DSA-Signatur" || bad "mTLS wolf->lyx: rc=$rc $(tail -2 "$TMP/wc") / $(tail -1 "$TMP/s")"
fi
echo; echo "Ergebnis: $P PASS, $F FAIL"
[ "$F" = 0 ] || exit 1
