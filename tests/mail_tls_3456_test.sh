#!/usr/bin/env bash
# tests/mail_tls_3456_test.sh — std.net.imap/smtp: TLS (993/465) und STARTTLS (#3456).
#
# Vorher: IMAP und SMTP sprachen nur Klartext, LOGIN schickte das Passwort offen.
# Gemessen in beiden Richtungen, je eigene Gegenstelle (ein Verbindungsversuch je Server):
#   - Erfolg: der Client sendet das Passwort erst nach dem Handschlag; die Gegenstelle
#     sieht es entschluesselt, der Mitschnitt (alle rohen Client-Bytes) enthaelt es nicht.
#   - STARTTLS mit NO (IMAP) bzw. 454 (SMTP): keine Verbindung, kein LOGIN, kein MAIL.
#   - Falscher Anker, falscher Name, Systemspeicher ohne den Anker: Handschlag scheitert,
#     der Socket ist zu, die Gegenstelle empfaengt keinen Befehl.
#   - Klartextverbindung: LOGIN wird abgewiesen, und es geht kein Byte hinaus.
# Ephemere Ports (bind 0). Gegenstellen: tests/net/mail_tls_server_3456.py.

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
SRV="$ROOT/tests/net/mail_tls_server_3456.py"

SRC="$ROOT/tests/net/mail_tls_3456.lyx"
if ! (ulimit -v 4000000; "$LYXC" "$SRC" --std-path="$ROOT" -o "$TMP/mail" >"$TMP/compile.log" 2>&1); then
  no "Uebersetzung" "$(tail -3 "$TMP/compile.log")"
  echo "=== $PASS PASS, $FAIL FAIL ==="; exit 1
fi

# --- Zertifikate: Gegenstelle (localhost), fremder Anker, Name fremd.test ----
mkcert() { # $1 Basisname, $2 SAN
  openssl req -x509 -newkey rsa:2048 -nodes -keyout "$TMP/$1.key" -out "$TMP/$1.pem" \
    -days 1 -subj "/CN=$2" -addext "subjectAltName=$3" >>"$TMP/openssl.log" 2>&1 &&
  openssl x509 -in "$TMP/$1.pem" -outform DER -out "$TMP/$1.der" 2>>"$TMP/openssl.log"
}
if ! mkcert ok localhost "DNS:localhost,IP:127.0.0.1" || \
   ! mkcert falsch falsch.test "DNS:falsch.test" || \
   ! mkcert fremd fremd.test "DNS:fremd.test"; then
  no "Zertifikate" "$(tail -2 "$TMP/openssl.log")"
  echo "=== $PASS PASS, $FAIL FAIL ==="; exit 1
fi

# --- Gegenstellen: je Szenario eine Verbindung ------------------------------
start() { # $1 Modus, $2 Zertifikat-Basis, $3 Name
  python3 -I "$SRV" "$1" "$TMP/$3.port" "$TMP/$3.log" "$TMP/$2.pem" "$TMP/$2.key" &
  PIDS="$PIDS $!"
}
start imaps ok imaps_ok
start imaps ok imaps_falsch
start imaps fremd imaps_fremd
start imaps ok imaps_sys
start imap_starttls ok imap_starttls
start imap_starttls_no ok imap_starttls_no
start imap_plain ok imap_plain
start smtps ok smtps
start smtp_starttls ok smtp_starttls
start smtp_starttls_no ok smtp_starttls_no
for _ in $(seq 1 100); do
  n=0; for f in imaps_ok imaps_falsch imaps_fremd imaps_sys imap_starttls imap_starttls_no imap_plain smtps smtp_starttls smtp_starttls_no; do
    [ -s "$TMP/$f.port" ] && n=$((n+1)); done
  [ "$n" -eq 10 ] && break; sleep 0.05
done
port() { cat "$TMP/$1.port" 2>/dev/null; }
for f in imaps_ok imaps_falsch imaps_fremd imaps_sys imap_starttls imap_starttls_no imap_plain smtps smtp_starttls smtp_starttls_no; do
  [ -n "$(port $f)" ] || { no "Gegenstelle $f" "kein Port"; echo "=== $PASS PASS, $FAIL FAIL ==="; exit 1; }
done

out="$(ulimit -v 4000000; \
  MAIL_IMAPS_PORT="$(port imaps_ok)" MAIL_IMAPS_FALSCH_PORT="$(port imaps_falsch)" \
  MAIL_IMAPS_FREMD_PORT="$(port imaps_fremd)" MAIL_IMAPS_SYS_PORT="$(port imaps_sys)" \
  MAIL_IMAP_STARTTLS_PORT="$(port imap_starttls)" MAIL_IMAP_STARTTLS_NO_PORT="$(port imap_starttls_no)" \
  MAIL_IMAP_PLAIN_PORT="$(port imap_plain)" \
  MAIL_SMTPS_PORT="$(port smtps)" MAIL_SMTP_STARTTLS_PORT="$(port smtp_starttls)" \
  MAIL_SMTP_STARTTLS_NO_PORT="$(port smtp_starttls_no)" \
  MAIL_CA_DER="$TMP/ok.der" MAIL_CA_FALSCH_DER="$TMP/falsch.der" MAIL_FREMD_DER="$TMP/fremd.der" \
  timeout 120 "$TMP/mail" 2>&1)"
rc=$?
[ "$rc" -ge 128 ] && no "Lauf" "rc=$rc (Signal)"
wait $PIDS 2>/dev/null; PIDS=""
echo "$out" | sed 's/^/  | /'

# --- Auswertung: Ergebnis des Lyx-Laufs --------------------------------------
for z in "imaps: verbunden ueber TLS" "imaps: LOGIN OK" \
         "imaps falscher Anker: abgewiesen" "imaps falscher Name: abgewiesen" \
         "imaps System-Store: abgewiesen" \
         "imap STARTTLS: verbunden ueber TLS" "imap STARTTLS: LOGIN OK" \
         "imap STARTTLS NO: abgewiesen" \
         "imap Klartext: verbunden, kein TLS" "imap Klartext: LOGIN abgewiesen" \
         "smtps: verbunden ueber TLS" "smtps: Nachricht gesendet" \
         "smtp STARTTLS: verbunden ueber TLS" "smtp STARTTLS: Nachricht gesendet" \
         "smtp STARTTLS 454: abgewiesen"; do
  if grep -qxF "$z: OK" <<<"$out"; then ok "$z"; else no "$z" "$(grep -F "$z" <<<"$out")"; fi
done

# --- Gegenseite: was der Server sah und was auf dem Draht stand ---------------
L() { cat "$TMP/$1.log" 2>/dev/null; }
# Erfolg: Passwort kam entschluesselt an, stand aber nicht im Mitschnitt.
L imaps_ok | grep -qx "LOGIN_PASS_SEEN=True tls=True" && ok "IMAPS: Gegenseite sieht das Passwort entschluesselt" || no "IMAPS entschluesselt" "$(L imaps_ok)"
L imaps_ok | grep -q "^RAW_BYTES=[1-9][0-9]* PASS_IM_DRAHT=False" && ok "IMAPS: Mitschnitt ohne Passwort (Bytes > 0)" || no "IMAPS Mitschnitt" "$(L imaps_ok)"
L imap_starttls | grep -qx "CMD STARTTLS tls=False" && L imap_starttls | grep -qx "LOGIN_PASS_SEEN=True tls=True" && ok "STARTTLS: STARTTLS im Klartext, LOGIN danach verschluesselt" || no "STARTTLS Ablauf" "$(L imap_starttls)"
L imap_starttls | grep -q "^RAW_BYTES=[1-9][0-9]* PASS_IM_DRAHT=False" && ok "STARTTLS: Mitschnitt ohne Passwort" || no "STARTTLS Mitschnitt" "$(L imap_starttls)"
L smtps | grep -qx "DATA_EMPFANGEN" && L smtps | grep -q "^RAW_BYTES=[1-9][0-9]* PASS_IM_DRAHT=False MARKER_IM_DRAHT=False" && ok "SMTPS: Nachricht entschluesselt angekommen, nicht im Draht" || no "SMTPS" "$(L smtps)"
L smtp_starttls | grep -qx "DATA_EMPFANGEN" && L smtp_starttls | grep -q "MARKER_IM_DRAHT=False" && ok "SMTP STARTTLS: Nachricht angekommen, nicht im Draht" || no "SMTP STARTTLS" "$(L smtp_starttls)"

# Abweisungen: der Client darf nach dem Fehler nichts mehr senden.
for z in imaps_falsch imaps_fremd imaps_sys; do
  L $z | grep -q "^TLS fehler=" && ! L $z | grep -q "^CMD " && ! L $z | grep -q "LOGIN_PASS_SEEN" && \
    ok "$z: Handschlag scheitert, kein Befehl gesendet" || no "$z" "$(L $z)"
done
L imap_starttls_no | grep -qx "CMD STARTTLS tls=False" && ! L imap_starttls_no | grep -q "^CMD LOGIN" && \
  L imap_starttls_no | grep -q "^RAW_BYTES=[1-9][0-9]* PASS_IM_DRAHT=False" && \
  ok "STARTTLS NO: danach kein LOGIN, kein Klartext-Rueckfall" || no "STARTTLS NO" "$(L imap_starttls_no)"
L imap_plain | grep -q "^RAW_BYTES=0 PASS_IM_DRAHT=False" && ! L imap_plain | grep -q "^CMD " && \
  ok "Klartext: kein Byte hinausgegangen (LOGIN abgewiesen)" || no "Klartext" "$(L imap_plain)"
L smtp_starttls_no | grep -qx "CMD STARTTLS tls=False" && ! L smtp_starttls_no | grep -q "^CMD MAIL" && \
  L smtp_starttls_no | grep -q "MARKER_IM_DRAHT=False" && \
  ok "SMTP STARTTLS 454: keine Nachricht, kein Klartext-Rueckfall" || no "SMTP 454" "$(L smtp_starttls_no)"

echo "=== $PASS PASS, $FAIL FAIL ==="
[ "$FAIL" -eq 0 ]
