#!/usr/bin/env bash
# tests/ldap_tls_3328_test.sh — std.net.ldap: LDAPS und ModifyRequest (#3328).
#
# Vorher: LDAPSetTLS setzte nur ein Flag, der Verkehr blieb Klartext, und
# LDAPBuildModifyRequest lieferte einen genullten 512-Byte-Block.
# Gemessen in beiden Richtungen:
#   - BER: die Nachricht wird von `openssl asn1parse` ganz gelesen (Laengen
#     stimmen, auch lang); eine unbekannte Operation wird abgewiesen.
#   - LDAPS: Handschlag mit einer TLS-Gegenstelle (selbst signiertes Zertifikat
#     als einziger Anker); der Mitschnitt auf dem Draht (Relais) enthaelt das
#     Passwort nicht, die TLS-Gegenstelle sieht es entschluesselt.
#   - Klartext-Gegenstelle: der Handschlag scheitert, der Socket ist danach
#     zu, und ein Bind sendet nichts (Rueckgabe -1).
# Ephemere Ports (bind 0), kein fester Port.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"
PIDS=""
cleanup() { for p in $PIDS; do kill "$p" 2>/dev/null; done; rm -rf "$TMP"; }
trap cleanup EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

SRC="$ROOT/tests/net/ldap_3328.lyx"
if ! (ulimit -v 4000000; "$LYXC" "$SRC" --std-path="$ROOT" -o "$TMP/ldap" >"$TMP/compile.log" 2>&1); then
  no "Uebersetzung" "$(tail -3 "$TMP/compile.log")"
  echo "=== $PASS PASS, $FAIL FAIL ==="; exit 1
fi

# --- 1. BER: rohes DER, von openssl gelesen ---------------------------------
(ulimit -v 4000000; LDAP_DUMP=1 timeout 20 "$TMP/ldap" > "$TMP/modify.der" 2>/dev/null)
if openssl asn1parse -inform DER -in "$TMP/modify.der" -i > "$TMP/asn1.txt" 2>&1; then
  ok "BER: openssl liest die ganze Nachricht (Laengen stimmen)"
else
  no "BER: openssl lehnt ab" "$(tail -2 "$TMP/asn1.txt")"
fi
grep -q "appl \[ 6 \]" "$TMP/asn1.txt" && ok "BER: [APPLICATION 6] = ModifyRequest" || no "BER: APPLICATION 6" "$(head -3 "$TMP/asn1.txt")"
grep -qE "ENUMERATED +:02$" "$TMP/asn1.txt" && ok "BER: Operation REPLACE (ENUMERATED 2)" || no "BER: ENUMERATED" "$(grep ENUM "$TMP/asn1.txt")"
grep -qE "cons: +SET" "$TMP/asn1.txt" && ok "BER: vals ist ein SET" || no "BER: SET" ""
grep -q "userPassword" "$TMP/asn1.txt" && ok "BER: Attributname im Paket" || no "BER: Attribut" ""

# --- 2. Zertifikat fuer die TLS-Gegenstelle ---------------------------------
if ! openssl req -x509 -newkey rsa:2048 -nodes -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
     -days 1 -subj "/CN=localhost" -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" \
     >"$TMP/openssl.log" 2>&1 || ! openssl x509 -in "$TMP/cert.pem" -outform DER -out "$TMP/ca.der" 2>>"$TMP/openssl.log"; then
  no "Zertifikat" "$(tail -2 "$TMP/openssl.log")"
  echo "=== $PASS PASS, $FAIL FAIL ==="; exit 1
fi

# --- 3. Gegenstellen starten, Ports aus Dateien lesen -----------------------
python3 -I "$ROOT/tests/net/ldap_tls_server_3328.py" tls   "$TMP/tlsport"   "$TMP/tls.log"   "$TMP/cert.pem" "$TMP/key.pem" &
PIDS="$PIDS $!"
python3 -I "$ROOT/tests/net/ldap_tls_server_3328.py" plain "$TMP/plainport" "$TMP/plain.log" &
PIDS="$PIDS $!"
for _ in $(seq 1 100); do [ -s "$TMP/tlsport" ] && [ -s "$TMP/plainport" ] && break; sleep 0.05; done
tlsport="$(cat "$TMP/tlsport" 2>/dev/null)"; plainport="$(cat "$TMP/plainport" 2>/dev/null)"
if [ -z "$tlsport" ] || [ -z "$plainport" ]; then
  no "Gegenstellen" "kein Port"; echo "=== $PASS PASS, $FAIL FAIL ==="; exit 1
fi

python3 -I "$ROOT/tests/net/ldap_tls_server_3328.py" proxy "$TMP/proxyport" "$TMP/wire.log" "$tlsport" &
PIDS="$PIDS $!"
for _ in $(seq 1 100); do [ -s "$TMP/proxyport" ] && break; sleep 0.05; done
proxyport="$(cat "$TMP/proxyport" 2>/dev/null)"

out="$(LDAP_TLS_PORT="$proxyport" LDAP_PLAIN_PORT="$plainport" LDAP_CA_DER="$TMP/ca.der" timeout 60 "$TMP/ldap" 2>&1)"
rc=$?
[ "$rc" -ge 128 ] && no "Lauf" "rc=$rc (Signal)"
wait $PIDS 2>/dev/null; PIDS=""

grep -q "^modify op 5 abgewiesen: OK$" <<<"$out"   && ok "Lyx: unbekannte Operation abgewiesen" || no "op 5" "$out"
grep -q "^modify Laenge lang: OK$"      <<<"$out"   && ok "Lyx: lange BER-Laenge" || no "lange Laenge" "$out"
grep -q "^ldaps handschlag: OK$"        <<<"$out"   && ok "LDAPS: Handschlag gegen Gegenstelle" || no "Handschlag" "$out"
grep -q "^ldaps bind ueber TLS: OK$"    <<<"$out"   && ok "LDAPS: Bind mit Antwort Erfolg" || no "Bind" "$out"
grep -q "^klartext: handschlag scheitert: OK$" <<<"$out" && ok "Klartext: Handschlag scheitert" || no "Klartext-Handschlag" "$out"
grep -q "^klartext: Socket zu: OK$"     <<<"$out"   && ok "Klartext: Socket nach Fehler zu" || no "Socket zu" "$out"
grep -q "^klartext: kein Bind gesendet: OK$" <<<"$out" && ok "Klartext: Bind sendet nichts" || no "kein Bind" "$out"

grep -q "TLS bind-passwort-im-klartext=True" "$TMP/tls.log"  && ok "Server TLS: Passwort kam entschluesselt an" || no "TLS-Gegenseite" "$(cat "$TMP/tls.log")"
grep -q "PLAIN bytes=[0-9]* bind-passwort-im-klartext=False" "$TMP/plain.log" && \
  ok "Server Klartext: kein Passwort auf der Leitung" || no "Klartext-Gegenseite" "$(cat "$TMP/plain.log")"

grep -q "WIRE bytes=[1-9][0-9]* passwort-im-draht=False" "$TMP/wire.log" && \
  ok "Mitschnitt: Passwort steht nicht im Draht (TLS-Verkehr vorhanden)" || no "Mitschnitt" "$(cat "$TMP/wire.log" 2>/dev/null)"

echo "=== $PASS PASS, $FAIL FAIL ==="
[ "$FAIL" -eq 0 ]
