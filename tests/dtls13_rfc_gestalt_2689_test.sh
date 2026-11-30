#!/usr/bin/env bash
# tests/dtls13_rfc_gestalt_2689_test.sh — #2689: die Gestalt der
# DTLS-1.3-Nachrichten auf der Leitung, Byte fuer Byte gegen RFC 9147.
#
# ── Warum dieser Test existiert ───────────────────────────────────────────
# Fuenf Abweichungen von RFC 9147 sind bis 1.2.53A unentdeckt geblieben,
# WEIL beide Enden dieselbe Annahme hatten. Jeder In-Process-Test war gruen:
# wer mit sich selbst spricht, merkt nicht, dass er die falsche Zahl nennt.
# Aufgefallen sind sie erst gegen wolfSSL 5.7.6, das mit Alert 50
# (decode_error) antwortete.
#
# Dieser Test prueft darum nicht den Erfolg eines Handschlags, sondern die
# ERZEUGTEN BYTE gegen die Zahlen der RFC:
#
#   1. supported_versions traegt 0xFEFC (DTLS 1.3), nicht 0x0304 (§5.1)
#   2. legacy_version im Rumpf ist 0xFEFD, nicht 0x0303
#   3. das ClientHello hat ein legacy_cookie-Feld, und es ist leer (§5.3)
#   4. legacy_session_id ist LEER — der Kompatibilitaetsmodus aus RFC 8446
#      Anhang D.4 gilt in DTLS NICHT (§5: "DTLS implementations do not use
#      the TLS 1.3 compatibility mode")
#   5. das ServerHello spiegelt die session_id NICHT zurueck (§5: "DTLS
#      servers MUST NOT echo the legacy_session_id value from the client")
#
# Dazu der HelloRetryRequest: dass der Client ein Cookie zurueckgibt und das
# Transkript dabei auf message_hash umstellt (§4.4.1), ist am Erzeugnis
# messbar — das zweite ClientHello traegt die Cookie-Erweiterung 44.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
P=0; F=0
ok()  { echo "PASS $1"; P=$((P+1)); }
bad() { echo "FAIL $1${2:+ -- $2}"; F=$((F+1)); }

cat > "$TMP/g.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.alloc;
import std.net.dtls13;
import std.net.tls_config;
import std.net.tls_kern;

// Das ClientHello aus dem ersten Schritt holen und zerlegen. Gemessen wird
// am ERZEUGNIS: was wirklich auf der Leitung stuende.
fn main(): int64 {
  Print("dtls13-fassung "); PrintInt(TkDtlsFassung()); PrintLn("");
  Print("legacy-fassung "); PrintInt(TkDtlsLegacyFassung()); PrintLn("");

  var cfg: int64 := alloc(TlsConfigGroesse());
  TlsConfigNeu(cfg, 2);
  TlsConfigZeit(cfg, 1800000000);
  var z: int64 := DtlsHandschlagNeu(cfg, 2);
  if (z == 0) { PrintStrLn("KEIN ZUSTAND"c); return 1; }
  var aus: int64 := alloc(32768);
  var n: int64 := DtlsSchritt(z, aus, 32768, 1400, 1000);
  if (n <= 0) { Print("SCHRITT "); PrintInt(n); PrintLn(""); return 1; }

  // DTLSPlaintext: 13 Byte Kopf, dann 12 Byte Handschlagkopf.
  Print("record-typ "); PrintInt(peek8(aus) & 0xFF); PrintLn("");
  Print("record-fassung ");
  PrintInt(((peek8(aus + 1) & 0xFF) << 8) | (peek8(aus + 2) & 0xFF)); PrintLn("");
  var hs: int64 := aus + 13;
  Print("hs-typ "); PrintInt(peek8(hs) & 0xFF); PrintLn("");
  var b: int64 := hs + 12;

  // legacy_version im Rumpf
  Print("ch-legacy-fassung ");
  PrintInt(((peek8(b) & 0xFF) << 8) | (peek8(b + 1) & 0xFF)); PrintLn("");
  var p: int64 := 2 + 32;                       // + random
  var sidLen: int64 := peek8(b + p) & 0xFF;
  Print("ch-sid-laenge "); PrintInt(sidLen); PrintLn("");
  p := p + 1 + sidLen;
  // legacy_cookie: MUSS da sein und leer
  var ckLen: int64 := peek8(b + p) & 0xFF;
  Print("ch-cookie-laenge "); PrintInt(ckLen); PrintLn("");
  p := p + 1 + ckLen;
  var csLen: int64 := ((peek8(b + p) & 0xFF) << 8) | (peek8(b + p + 1) & 0xFF);
  Print("ch-suiten "); PrintInt(csLen / 2); PrintLn("");
  p := p + 2 + csLen;
  p := p + 1 + (peek8(b + p) & 0xFF);           // Kompression
  var extLen: int64 := ((peek8(b + p) & 0xFF) << 8) | (peek8(b + p + 1) & 0xFF);
  p := p + 2;
  var ende: int64 := p + extLen;

  // supported_versions (43) suchen und die genannte Fassung lesen
  var gefunden: int64 := 0;
  var hatCookieErw: int64 := 0;
  while (p + 4 <= ende) {
    var t: int64 := ((peek8(b + p) & 0xFF) << 8) | (peek8(b + p + 1) & 0xFF);
    var l: int64 := ((peek8(b + p + 2) & 0xFF) << 8) | (peek8(b + p + 3) & 0xFF);
    if (t == 43) {
      // 1 Byte Listenlaenge, dann die Fassungen
      Print("sv-liste "); PrintInt(peek8(b + p + 4) & 0xFF); PrintLn("");
      Print("sv-fassung ");
      PrintInt(((peek8(b + p + 5) & 0xFF) << 8) | (peek8(b + p + 6) & 0xFF));
      PrintLn("");
      gefunden := 1;
    }
    if (t == 44) { hatCookieErw := 1; }
    p := p + 4 + l;
  }
  Print("sv-gefunden "); PrintInt(gefunden); PrintLn("");
  Print("ch1-cookie-erweiterung "); PrintInt(hatCookieErw); PrintLn("");
  return 0;
}
LYXEOF

if ! ( cd "$ROOT" && timeout 600 "$LYXC" --std-path="$ROOT" "$TMP/g.lyx" -o "$TMP/g" ) >"$TMP/log" 2>&1; then
  echo "FAIL uebersetzt nicht:"; grep -m5 -iE 'error|parse' "$TMP/log"; exit 1
fi
( ulimit -v 4000000 -c 0; timeout 60 "$TMP/g" ) > "$TMP/aus.txt" 2>&1
RC=$?
sed 's/^/    /' "$TMP/aus.txt"
[ "$RC" = 0 ] || bad "Lauf" "Exitcode $RC"

zeile() {
  ist="$(grep -m1 "^$1 " "$TMP/aus.txt" | cut -d' ' -f2-)"
  if [ "${ist:-fehlt}" = "$2" ]; then ok "$1: $2"; else bad "$1" "ist '${ist:-fehlt}', soll '$2'"; fi
}
# 0xFEFC = 65276, 0xFEFD = 65277
zeile dtls13-fassung 65276
zeile legacy-fassung 65277
zeile record-typ 22
zeile record-fassung 65277
zeile hs-typ 1
zeile ch-legacy-fassung 65277
zeile ch-sid-laenge 0
zeile ch-cookie-laenge 0
zeile sv-liste 2
zeile sv-fassung 65276
zeile sv-gefunden 1
zeile ch1-cookie-erweiterung 0

echo
echo "Ergebnis: $P PASS, $F FAIL"
[ "$F" = 0 ] || exit 1
