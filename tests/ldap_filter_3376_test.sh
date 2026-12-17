#!/usr/bin/env bash
# tests/ldap_filter_3376_test.sh -- #3376 (LDAP): Suchfilter als BER, Freigabe der
# Antwort, Lesetimeout unter TLS.
# Vorher: der Filter ging als OCTET STRING mit Text hinaus (ein echter Server weist
# das ab), LDAPBuildFilterPresent schrieb einen zusaetzlichen OCTET-STRING-Kopf,
# grosse Antworten blieben nach munmap(buf, 8192) gemappt, TLSRead blockierte ewig.
# Die Gegenstelle (ldap_filter_3376_server.py) liest jeden Filter STRENG als
# Filter-CHOICE aus RFC 4511 und protokolliert ihn als Text. Beide Seiten:
# richtiger BER wird angenommen, Text-OCTET-STRING abgewiesen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; PASS=0; FAIL=0; SRVPID=""
trap '[ -n "$SRVPID" ] && kill $SRVPID 2>/dev/null; rm -rf "$TMP"' EXIT
ulimit -c 0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }
command -v python3 >/dev/null 2>&1 || { echo "SKIP kein python3"; echo "--- 0 PASS, 0 FAIL"; exit 0; }
if ! (ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$ROOT/tests/net/ldap_filter_3376.lyx" -o "$TMP/p" >"$TMP/b.log" 2>&1); then
  no "uebersetzen" "$(grep -i error "$TMP/b.log" | head -3)"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
warte() { for _ in $(seq 1 100); do [ -s "$1" ] && return 0; sleep 0.05; done; return 1; }

# --- A. Filter, Alt-Format, Freigabe ---
python3 -I "$ROOT/tests/net/ldap_filter_3376_server.py" filter "$TMP/port" "$TMP/log" &
SRVPID=$!
warte "$TMP/port" || { no "Gegenstelle" "kein Port"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }
OUT="$( ulimit -v 4000000; LDAP_MODE=filter LDAP_PORT="$(cat "$TMP/port")" timeout 60 "$TMP/p" 2>&1 )"
sleep 0.3
echo "$OUT" | grep -qx "bind=0" && ok "Bind" || no "Bind" "$OUT"
# present: A [7] 0x87, Laenge 11, dann 'o' (111), Gesamtlaenge 13; equality: 0xA3 (163), Laenge 9, 04, ... Wertbeginn b (98), Gesamtlaenge 11
echo "$OUT" | grep -qx "present=135,11,111,13" && ok "LDAPBuildFilterPresent: [7] mit dem Namen selbst" || no "present" "$(echo "$OUT" | grep present)"
echo "$OUT" | grep -qx "equal=163,9,4,98,11" && ok "LDAPBuildFilterEqual: [3] { 04, 04 }, exakte Laenge" || no "equal" "$(echo "$OUT" | grep equal)"
erwartet() {
  if grep -qxF "filter=$1" "$TMP/log"; then ok "Server liest BER-Filter $1"; else no "Filter $1" "Log: $(tr '\n' '|' < "$TMP/log")"; fi
}
erwartet '(objectClass=*)'
erwartet '(cn=admin)'
erwartet '(&(objectClass=person)(|(cn=a*)(sn=*son))(!(uid=x)))'
erwartet '(cn=a*b*c)'
erwartet '(cn=*mid*)'
erwartet '(age>=18)'
erwartet '(age<=65)'
erwartet '(cn~=jon)'
erwartet '(cn=a\2ab)'
erwartet '(cn=bob)'
erwartet '(&)'
[ "$(grep -c '^FEHLER=' "$TMP/log")" = 1 ] && ok "genau eine Anfrage abgewiesen (das Text-Format von Hand)" || no "FEHLER-Zahl" "$(grep FEHLER "$TMP/log")"
grep -q '^FEHLER=kein Filter-CHOICE (Tag 04)' "$TMP/log" && ok "Text-OCTET-STRING wird von der strengen Gegenstelle abgewiesen" || no "Alt-Format" "$(grep FEHLER "$TMP/log")"
echo "$OUT" | grep -qx "alt_code=2" && ok "Alt-Format: Done mit Ergebnis 2 (protocolError)" || no "alt_code" "$OUT"
n=$(echo "$OUT" | grep -c '^neg=.* -> 0 0$')
[ "$n" = 9 ] && ok "9 kaputte oder nicht unterstuetzte Filter: kein BER, keine Suchanfrage" || no "neg" "$n: $(echo "$OUT" | grep '^neg=')"
w="$(echo "$OUT" | sed -n 's/^vm_wachstum_seiten=//p')"
if [ -n "$w" ] && [ "$w" -lt 40 ]; then ok "30 Antworten ueber 40000 Byte, mit LDAPFreeResponse frei: Adressraum waechst um $w Seiten"; else no "Freigabe" "Wachstum=$w; $(echo "$OUT" | tail -3)"; fi
echo "$OUT" | grep -q '^big=0' && no "grosse Antwort fehlt" || ok "alle grossen Antworten angekommen"
kill $SRVPID 2>/dev/null; SRVPID=""

# --- B. TLS: Gegenstelle schweigt, Lesetimeout 1 s ---
if command -v openssl >/dev/null 2>&1 && openssl req -x509 -newkey rsa:2048 -nodes -keyout "$TMP/key.pem" -out "$TMP/cert.pem" \
     -days 1 -subj "/CN=localhost" -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" >"$TMP/o.log" 2>&1 \
   && openssl x509 -in "$TMP/cert.pem" -outform DER -out "$TMP/ca.der" 2>>"$TMP/o.log"; then
  python3 -I "$ROOT/tests/net/ldap_filter_3376_server.py" silent "$TMP/port2" "$TMP/log2" "$TMP/cert.pem" "$TMP/key.pem" &
  SRVPID=$!
  warte "$TMP/port2" || no "TLS-Gegenstelle" "kein Port"
  t0=$(date +%s)
  OUT2="$( ulimit -v 4000000; LDAP_MODE=tls LDAP_PORT="$(cat "$TMP/port2")" LDAP_CA_DER="$TMP/ca.der" timeout 20 "$TMP/p" 2>&1 )"; rc=$?
  t1=$(date +%s)
  echo "$OUT2" | grep -qx "tls=0" && ok "TLS-Handschlag" || no "TLS-Handschlag" "$OUT2"
  echo "$OUT2" | grep -qx "bind=-1" && [ "$rc" = 0 ] && [ $((t1-t0)) -lt 10 ] \
    && ok "schweigende TLS-Gegenstelle: Bind kehrt nach $((t1-t0)) s mit -1 zurueck (Timeout 1 s)" \
    || no "TLS-Lesetimeout" "rc=$rc dauer=$((t1-t0)) $OUT2"
else
  echo "SKIP openssl fehlt (TLS-Timeout nicht gemessen)"
fi
echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
