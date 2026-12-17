#!/usr/bin/env bash
# tests/quic_schutz_3375_test.sh -- #3375 (QUIC): Initial-Schluesselableitung,
# Header-Schutz, Paketschutz, Schluesselerneuerung, PN-Rekonstruktion, Replay-Fenster.
#
# Gemessen wird der WERT, nicht das Vorhandensein:
#  1. RFC 9001 Anhang A, woertlich: A.1 (Initial-Geheimnisse, Schluessel, IV und
#     HP-Schluessel beider Seiten), A.2 (Maske 437b9aec36, geschuetzter Kopf
#     c000000001088394c8f03e5157080000449e7b9aec34), A.3 (Maske 2ec0d8356a), A.5
#     ("ku" = 1223504755036d556342ee9361d253421a826c9ecdf3c7148684b36b714881f9),
#     RFC 9000 A.3 (PN 0xa82f9b32).
#  2. Eine unabhaengige Implementierung (Python: hmac, hashlib, cryptography)
#     schuetzt ein ganzes Initial-Paket; Lyx erzeugt DASSELBE Paket bitgleich und
#     oeffnet das der Gegenstelle.
#  3. Beide Seiten: jedes verfaelschte Byte des Pakets wird abgewiesen, das
#     unversehrte angenommen; falscher Schluessel und falsche PN-Basis scheitern.
#  4. Replay-Fenster: neue PN wird angenommen, dieselbe zum zweiten Mal, eine zu
#     alte und eine negative NICHT; dasselbe echte Paket besteht das Tag zweimal,
#     das Fenster nur einmal.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }
if ! (ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$ROOT/tests/net/quic_schutz_3375.lyx" -o "$TMP/q" >"$TMP/b.log" 2>&1); then
  no "uebersetzen" "$(grep -i error "$TMP/b.log" | head -3)"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
HAVE_PY=1
python3 -I -c "import cryptography" 2>/dev/null || HAVE_PY=0
if [ $HAVE_PY = 1 ]; then
  python3 -I "$ROOT/tests/net/quic_schutz_3375_ref.py" "$TMP/pkt" > "$TMP/ref.txt" 2>"$TMP/ref.err" || { no "Referenz" "$(tail -2 "$TMP/ref.err")"; HAVE_PY=0; }
fi
[ -f "$TMP/pkt" ] || : > "$TMP/pkt"
OUT="$( ulimit -v 4000000; QPKT="$TMP/pkt" timeout 60 "$TMP/q" 2>&1 )"; rc=$?
[ "$rc" -lt 128 ] || no "Lauf" "rc=$rc"
w() { echo "$OUT" | sed -n "s/^$1=//p" | head -1; }
chk() { # name erwartet bezeichnung
  [ "$(w "$1")" = "$2" ] && ok "$3" || no "$3" "$1: erwartet $2, ist '$(w "$1")'"
}
# 1. RFC 9001 Anhang A
chk c_secret c00cf151ca5be075ed0ebfb5c80323c42d6b7db67881289af4008f1f6c357aea "A.1 client_initial_secret"
chk c_key 1f369613dd76d5467730efcbe3b1a22d "A.1 client key"
chk c_iv fa044b2f42a3fd3b46fb255c "A.1 client iv"
chk c_hp 9f50449e04a0e810283a1e9933adedd2 "A.1 client hp"
chk s_secret 3c199828fd139efd216c155ad844cc81fb82fa8d7446fa7d78be803acdda951b "A.1 server_initial_secret"
chk s_key cf3a5331653c364c88f0f379b6067e37 "A.1 server key"
chk s_iv 0ac1493ca1905853b0bba03e "A.1 server iv"
chk s_hp c206b8d9b9f0f37644430b490eeaa314 "A.1 server hp"
chk mask_client 437b9aec36 "A.2 Header-Schutz-Maske"
chk hp_protected c000000001088394c8f03e5157080000449e7b9aec34 "A.2 geschuetzter Kopf"
chk hp_unprotected c300000001088394c8f03e5157080000449e00000002 "A.2 Kopf nach Aufhebung des Schutzes"
chk hp_unprot_pnlen 4 "A.2 PN-Laenge nach Aufhebung"
chk mask_server 2ec0d8356a "A.3 Header-Schutz-Maske (Server)"
chk ku 1223504755036d556342ee9361d253421a826c9ecdf3c7148684b36b714881f9 "A.5 Schluesselerneuerung (quic ku)"
chk pn_rfc 2821692210 "RFC 9000 A.3: PN 0xa82f9b32 aus 0x9b32 und 0xa82f30ea"
chk pn_erste 0 "PN-Rekonstruktion ohne Vorgaenger"
chk pn_vor 259 "PN-Rekonstruktion ueber die Fenstergrenze (3 -> 259)"
chk hp_kurz -1 "Header-Schutz: Paket zu kurz fuer das Muster wird abgewiesen"
# 2. unabhaengige Implementierung
if [ $HAVE_PY = 1 ]; then
  grep -v '^r_\|^paket_\|^angenommen' <<<"$OUT" > "$TMP/lyx.txt"
  if diff -q "$TMP/lyx.txt" "$TMP/ref.txt" >/dev/null; then
    ok "alle $(wc -l < "$TMP/ref.txt") Werte (Schluessel, Masken, ku/ku2, ganzes Paket, Oeffnen, Verfaelschung) = unabhaengige Referenz"
  else
    no "Abweichung von der Referenz" "$(diff "$TMP/lyx.txt" "$TMP/ref.txt" | head -4 | cut -c1-120)"
  fi
else
  echo "SKIP python3-cryptography fehlt: Paket gegen unabhaengige Referenz nicht gemessen"
fi
# 3. beide Seiten
chk open_len 288 "Paket der Gegenstelle wird geoeffnet"
chk open_pn 305419896 "PN aus gekuerzter PN und largest rekonstruiert (0x12345678)"
chk open_klartext_gleich 1 "Klartext bitgleich"
chk verfaelscht_angenommen 0 "jedes der 326 verfaelschten Bytes wird abgewiesen"
chk unversehrt_len 288 "unversehrtes Paket wird danach angenommen"
chk falscher_schluessel -1 "falscher Schluessel: abgewiesen"
chk falsche_pn_basis -1 "falsche PN-Basis (andere Nonce): abgewiesen"
# 4. Replay-Fenster
chk r_0 1 "Replay: erste PN neu"
chk r_0_nochmal 0 "Replay: dieselbe PN noch einmal abgewiesen"
chk r_2_spaet_neu 1 "Replay: spaet eintreffende, noch nicht gesehene PN angenommen"
chk r_2_nochmal 0 "Replay: ... und beim zweiten Mal abgewiesen"
chk r_999 1 "Replay: PN im Fenster hinter einem Sprung angenommen"
chk r_999_nochmal 0 "Replay: ... einmal"
chk r_744_zu_alt 0 "Replay: PN hinter dem Fenster abgewiesen"
chk r_745 1 "Replay: aelteste PN im Fenster angenommen"
chk r_1000_nach_1256 0 "Replay: nach Fensterverschiebung zu alt"
chk r_1255_neu_nach_sprung 1 "Replay: Ring nach der Verschiebung wieder frei"
chk r_999_nach_1256 0 "Replay: alte PN nach der Verschiebung abgewiesen"
chk r_neg 0 "Replay: negative PN abgewiesen"
chk r_gross 1 "Replay: Sprung ueber das ganze Fenster"
chk r_gross_nochmal 0 "Replay: ... einmal"
chk r_1256_nach_gross 0 "Replay: nach dem grossen Sprung zu alt"
chk paket_1 11 "dasselbe Paket, 1. Mal: Tag ok, Fenster neu"
chk paket_2 10 "dasselbe Paket, 2. Mal: Tag ok, Fenster Replay"
echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
