#!/usr/bin/env bash
# tests/ldap_lesen_3370_test.sh — #3370 (LDAP): Laengen, Lesen ueber mehrere Segmente.
# Vorher: Bind mit langem DN/Passwort malformed (Laengenplatzhalter), Antwort nur
# ein read() (8192 Byte), Suchergebnis nicht lesbar. Gemessen wird der Wert:
# die Gegenstelle prueft jede Anfrage als BER und liefert Antworten in Stuecken.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; PASS=0; FAIL=0; SRVPID=""
trap '[ -n "$SRVPID" ] && kill $SRVPID 2>/dev/null; rm -rf "$TMP"' EXIT
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }
command -v python3 >/dev/null 2>&1 || { echo "SKIP kein python3"; echo "--- 0 PASS, 0 FAIL"; exit 0; }
if ! "$LYXC" --std-path="$ROOT" "$ROOT/tests/net/ldap_lesen_3370.lyx" -o "$TMP/p" >"$TMP/b.log" 2>&1; then
  no "uebersetzen" "$(tail -3 "$TMP/b.log")"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
python3 -I "$ROOT/tests/net/ldap_lesen_3370_server.py" "$TMP/port" "$TMP/log" &
SRVPID=$!
for _ in $(seq 1 50); do [ -s "$TMP/port" ] && break; sleep 0.1; done
OUT="$( ulimit -v 4000000; LDAP_PORT="$(cat "$TMP/port")" timeout 40 "$TMP/p" 2>&1 )"
sleep 0.5
grep -q "^op=60 .*gueltig=True" "$TMP/log" && ok "Bind mit 300-Byte-DN/Passwort ist gueltiges BER" || no "Bind-BER" "$(cat "$TMP/log")"
grep -q "^op=63 .*gueltig=True" "$TMP/log" && ok "Search mit 200-Byte-BaseDN ist gueltiges BER" || no "Search-BER" "$(cat "$TMP/log")"
grep -q "^op=42 .*gueltig=True" "$TMP/log" && ok "Unbind ist gueltiges BER" || no "Unbind-BER" "$(cat "$TMP/log")"
echo "$OUT" | grep -qx "bind=0" && ok "Bind: Ergebnis 0 trotz in Stuecken gelieferter Antwort" || no "bind" "$OUT"
echo "$OUT" | grep -qx "dn=9:cn=x,dc=y" && ok "Suchergebnis (>8192 Byte, gestueckelt): DN gelesen" || no "dn" "$OUT"
echo "$OUT" | grep -qx "mail=a@b.example" && ok "Attribut mail gelesen" || no "mail" "$OUT"
echo "$OUT" | grep -qx "gross=9000:180" && ok "Attribut mit 9000 Byte ganz (ueber die 8192er Grenze)" || no "gross" "$OUT"
echo "$OUT" | grep -qx "done=0" && ok "SearchResultDone hinter dem Eintrag erreicht" || no "done" "$OUT"
echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
