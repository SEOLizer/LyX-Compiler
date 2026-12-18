#!/usr/bin/env bash
# tests/mail_auth_3491_test.sh — std.net.smtp/imap: SMTP AUTH und Zeitlimits (#3491).
#
# Gemessen an lokalen Gegenstellen (tests/net/mail_tls_server_3456.py):
#   - AUTH PLAIN und (nach 504) AUTH LOGIN: 235; falsches Passwort: 535.
#     Die Gegenstelle prueft die dekodierten Zugangsdaten.
#   - ohne TLS sendet SMTPAuth keinen Befehl.
#   - stumme Gegenstelle (Begruessung, Handschlag): Abbruch nach 10 s, nicht nie.
#   - IMAP LOGIN ohne Schlusszeile: IMAP_ERROR (-1), kein Erfolg.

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

if ! (ulimit -v 4000000; "$LYXC" "$ROOT/tests/net/mail_auth_3491.lyx" --std-path="$ROOT" -o "$TMP/mail" >"$TMP/compile.log" 2>&1); then
  no "Uebersetzung" "$(tail -3 "$TMP/compile.log")"
  echo "=== $PASS PASS, $FAIL FAIL ==="; exit 1
fi
if ! { openssl req -x509 -newkey rsa:2048 -nodes -keyout "$TMP/ok.key" -out "$TMP/ok.pem" \
         -days 1 -subj "/CN=localhost" -addext "subjectAltName=DNS:localhost" &&
       openssl x509 -in "$TMP/ok.pem" -outform DER -out "$TMP/ok.der"; } >"$TMP/openssl.log" 2>&1; then
  no "Zertifikat" "$(tail -2 "$TMP/openssl.log")"
  echo "=== $PASS PASS, $FAIL FAIL ==="; exit 1
fi

# $1 Name, $2 Modus der Gegenstelle, $3 Fall. Ergebnis: $TMP/$1.{out,sek,log}
lauf() {
  python3 -I "$ROOT/tests/net/mail_tls_server_3456.py" "$2" "$TMP/$1.port" "$TMP/$1.log" "$TMP/ok.pem" "$TMP/ok.key" &
  local srv=$!
  for _ in $(seq 1 100); do [ -s "$TMP/$1.port" ] && break; sleep 0.05; done
  local t0=$SECONDS
  (ulimit -v 4000000; MAIL_PORT="$(cat "$TMP/$1.port")" MAIL_FALL="$3" MAIL_CA_DER="$TMP/ok.der" \
     timeout 45 "$TMP/mail" >"$TMP/$1.out" 2>&1; echo "rc=$?" >>"$TMP/$1.out")
  echo $((SECONDS - t0)) >"$TMP/$1.sek"
  wait "$srv"
}
for z in "plain smtps_auth 1" "falsch smtps_auth 2" "login smtps_auth_login 1" \
         "login_falsch smtps_auth_login 2" "klar smtp_starttls 3" \
         "s_greet stumm 4" "s_tls stumm 5" "i_greet stumm 6" "i_tls stumm 7" \
         "i_login imaps_haengt 8" "senden smtp_starttls_auth 9"; do
  lauf $z & PIDS="$PIDS $!"
done
wait $PIDS; PIDS=""

erw() { # $1 Name, $2 Ausgabe, $3 Beschreibung
  if [ "$(cat "$TMP/$1.out")" = "$2"$'\n'"rc=0" ]; then ok "$3"; else no "$3" "$(tr '\n' ' ' <"$TMP/$1.out") / $(tr '\n' ' ' <"$TMP/$1.log")"; fi
}
frist() { # $1 Name
  local s; s=$(cat "$TMP/$1.sek")
  if [ "$s" -ge 8 ] && [ "$s" -le 30 ]; then ok "$1: Abbruch nach $s s"; else no "$1 Frist" "$s s"; fi
}
log() { grep -qx "$2" "$TMP/$1.log"; }
erw plain 235 "AUTH PLAIN angenommen"
log plain "AUTH PLAIN gut=True" && ok "Gegenstelle: PLAIN-Zugangsdaten stimmen" || no "PLAIN Log" "$(cat "$TMP/plain.log")"
grep -q "PASS_IM_DRAHT=False" "$TMP/plain.log" && ok "PLAIN: Passwort nicht im Klartext" || no "PLAIN Draht"
erw falsch 535 "AUTH PLAIN falsches Passwort: 535"
erw login 235 "Rueckfall auf AUTH LOGIN angenommen"
log login "AUTH LOGIN gut=True" && ok "Gegenstelle: LOGIN-Zugangsdaten stimmen" || no "LOGIN Log" "$(cat "$TMP/login.log")"
erw login_falsch 535 "AUTH LOGIN falsches Passwort: 535"
erw senden 2351 "STARTTLS: AUTH 235, danach SMTPSend == 1"
erw klar "1-1" "ohne TLS: SMTPAuth -1"
! grep -q "^CMD " "$TMP/klar.log" && ok "ohne TLS: kein Befehl gesendet" || no "Klartext" "$(cat "$TMP/klar.log")"
for z in s_greet s_tls i_greet i_tls; do
  erw $z 0 "$z: stumme Gegenstelle, nicht verbunden"
  frist $z
done
erw i_login -1 "IMAP LOGIN ohne Schlusszeile: IMAP_ERROR"
frist i_login

echo "=== $PASS PASS, $FAIL FAIL ==="
[ "$FAIL" -eq 0 ]
