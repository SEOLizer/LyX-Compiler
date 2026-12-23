#!/usr/bin/env bash
# tests/tls13_sni_2649_test.sh — #2649: der Client sendet `server_name` (SNI),
# sobald `TlsConfigHost` gesetzt ist — und sonst nicht.
#
# ── Was gemeldet war, und was gemessen ist ────────────────────────────────
# #2649 beschrieb ein ClientHello mit vier Erweiterungen und ohne
# `server_name`, trotz gesetztem `TlsConfigHost`. Gemessen mit lyxc 1.2.51C
# auf x86 ist die Erweiterung da; der gemeldete Stand (1.2.48A) baute gegen
# einen lyxos-Unit-Baum, der mit 1.2.40E erzeugt war — also VOR `TkExtSni`
# (1.2.46A). Dieser Test haelt den Zustand fest, damit die Frage nicht noch
# einmal von der Herkunft der Artefakte abhaengt.
#
# ── Zwei Ebenen, und beide braucht es ─────────────────────────────────────
# 1. AM ERZEUGNIS, ohne Netz: das ClientHello wird mit `TlsAusgabe` geholt
#    und nach der Erweiterung 0x0000 durchsucht. Das laeuft auf JEDEM Ziel,
#    auch auf dem IR-Weg (arm64/riscv64) — und genau dort liegt der
#    gemeldete Fall, denn lyxos teilt diesen Weg. Sockets gehen dort nicht
#    (`sys_socket` ist auf arm64/riscv nicht behandelt), ein Interop-Test
#    allein wuerde die Dimension also nie erreichen.
# 2. GEGEN OPENSSL auf x86: dass eine FREMDE Umsetzung unsere Bytes als
#    `server_name` liest und den richtigen Namen daraus zieht. Der
#    Bytescan allein belegt nur, dass wir schreiben, was wir selbst lesen.
#
# ── Beide Seiten ──────────────────────────────────────────────────────────
# Ohne `TlsConfigHost` darf die Erweiterung NICHT erscheinen. Ein Test, der
# nur ihr Vorhandensein prueft, waere auch von einer Umsetzung erfuellt, die
# immer irgendein SNI schickt — und die waere falsch, denn fuer eine
# Verbindung auf eine IP-Adresse gehoert kein server_name ins Hello.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"; [ -n "${SPID:-}" ] && kill "$SPID" 2>/dev/null' EXIT

PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }

# ── Teil 1: der Bytescan am ClientHello, ohne Netz ────────────────────────
cat > "$TMP/sni.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.alloc;
import std.net.tls13;

// Sucht die Erweiterung `typ` in einem ClientHello und gibt die Laenge ihres
// Inhalts zurueck; -1, wenn sie fehlt. Gelesen wird die Struktur, nicht ein
// Bytemuster geraten: Record (5) -> Handshake (4) -> ClientHello.
fn extFinden(b: int64, n: int64, typ: int64): int64 {
    if (n < 45) { return -1; }
    var p: int64 := 5 + 4;                 // Record- und Handschlagkopf
    p := p + 2 + 32;                       // legacy_version, random
    if (p >= n) { return -1; }
    var sidLen: int64 := peek8(b + p);     // legacy_session_id
    p := p + 1 + sidLen;
    if (p + 2 > n) { return -1; }
    var csLen: int64 := peek8(b + p) * 256 + peek8(b + p + 1);
    p := p + 2 + csLen;                    // cipher_suites
    if (p >= n) { return -1; }
    var compLen: int64 := peek8(b + p);
    p := p + 1 + compLen;                  // legacy_compression_methods
    if (p + 2 > n) { return -1; }
    var extGesamt: int64 := peek8(b + p) * 256 + peek8(b + p + 1);
    p := p + 2;
    var ende: int64 := p + extGesamt;
    if (ende > n) { ende := n; }
    while (p + 4 <= ende) {
        var t: int64 := peek8(b + p) * 256 + peek8(b + p + 1);
        var l: int64 := peek8(b + p + 2) * 256 + peek8(b + p + 3);
        if (t == typ) { return l; }
        p := p + 4 + l;
    }
    return -1;
}

// Der Inhalt der SNI-Erweiterung: Liste (2) | typ (1) | Namenslaenge (2) |
// Name. Zurueck kommt die Namenslaenge, damit der Test den WERT vergleichen
// kann und nicht nur das Vorhandensein.
fn sniNameLen(b: int64, n: int64): int64 {
    var l: int64 := extFinden(b, n, 0);
    if (l < 5) { return -1; }
    var p: int64 := 0;
    var suche: int64 := 5 + 4 + 2 + 32;
    var sidLen: int64 := peek8(b + suche);
    suche := suche + 1 + sidLen;
    var csLen: int64 := peek8(b + suche) * 256 + peek8(b + suche + 1);
    suche := suche + 2 + csLen;
    var compLen: int64 := peek8(b + suche);
    suche := suche + 1 + compLen + 2;
    var ende: int64 := n;
    while (suche + 4 <= ende) {
        var t: int64 := peek8(b + suche) * 256 + peek8(b + suche + 1);
        var el: int64 := peek8(b + suche + 2) * 256 + peek8(b + suche + 3);
        if (t == 0) { p := suche + 4; suche := ende; }
        else { suche := suche + 4 + el; }
    }
    if (p == 0) { return -1; }
    return peek8(b + p + 3) * 256 + peek8(b + p + 4);
}

fn hello(mitHost: int64, puf: int64): int64 {
    var host: pchar := "pruefhost.example"c;
    var cfg: int64 := alloc(TlsConfigGroesse());
    TlsConfigNeu(cfg, 2);
    if (mitHost == 1) { TlsConfigHost(cfg, host as int64, StrLen(host)); }
    TlsConfigZeit(cfg, 1800000000);
    // Kettenpruefung AUS, und das ist hier kein Nachlassen: gemessen bricht
    // `TlsSchritt` sonst sofort mit E_KONFIG ab (trustN == 0, Wachter aus
    // #2647) und liefert statt des ClientHello einen Alert 80 — die Sonde
    // misst dann die Konfiguration und nicht das Hello. SNI haengt nicht an
    // der Kettenpruefung; die prueft tests/tls13_handschlag_test.sh.
    // So bleibt dieser Test ausserdem ohne Zertifikatsdateien und damit auch
    // auf den IR-Zielen fahrbar.
    TlsConfigKettePruefen(cfg, 0);
    var c: int64 := TlsNeu(cfg);
    TlsSchritt(c);
    return TlsAusgabe(c, puf, 32768);
}

fn main(): int64 {
    var puf: int64 := alloc(32768);
    var n1: int64 := hello(1, puf);
    Print("mit-host-hellolaenge "); PrintInt(n1); PrintLn("");
    Print("mit-host-sni-namenslaenge "); PrintInt(sniNameLen(puf, n1)); PrintLn("");
    var n0: int64 := hello(0, puf);
    Print("ohne-host-hellolaenge "); PrintInt(n0); PrintLn("");
    Print("ohne-host-sni "); PrintInt(extFinden(puf, n0, 0)); PrintLn("");
    return 0;
}
LYXEOF

# "pruefhost.example" sind 17 Zeichen — der Test vergleicht den WERT.
cat > "$TMP/soll.txt" <<'SOLLEOF'
mit-host-sni-namenslaenge 17
ohne-host-sni -1
SOLLEOF

pruefe_ziel() {   # ziel, emulator ("" = nativ)
  local ziel="$1" emu="${2:-}"
  local flag=""
  [ "$ziel" != "x86_64" ] && flag="--target=$ziel"
  if [ "$ziel" != "x86_64" ] && [ -z "$emu" ]; then
    echo "    SKIP $ziel: kein Emulator im Pfad (tests/lib/qemu.sh)"
    return 0
  fi
  if ! ( cd "$ROOT" && timeout 900 "$LYXC" $flag --std-path="$ROOT" \
           "$TMP/sni.lyx" -o "$TMP/sni_$ziel" ) > "$TMP/log_$ziel" 2>&1; then
    no "$ziel uebersetzt" "$(grep -m1 -iE 'error|unbekannter Name' "$TMP/log_$ziel")"
    return 0
  fi
  if ! ( ulimit -v 8000000 -c 0; timeout 300 $emu "$TMP/sni_$ziel" \
           > "$TMP/ist_$ziel.txt" 2>&1 ); then
    no "$ziel laeuft" "$(tail -1 "$TMP/ist_$ziel.txt")"
    return 0
  fi
  local z
  while IFS= read -r z; do
    if grep -qxF "$z" "$TMP/ist_$ziel.txt"; then
      ok "$ziel: $z"
    else
      no "$ziel: '$z'" "ist: '$(grep -m1 "${z%% *}" "$TMP/ist_$ziel.txt")'"
    fi
  done < "$TMP/soll.txt"
}

echo "--- SNI am ClientHello, ohne Netz (alle Ziele) ---"
pruefe_ziel x86_64
pruefe_ziel arm64   "$QEMU_ARM64"
pruefe_ziel riscv64 "$QEMU_RISCV64"

# ── Teil 2: eine FREMDE Umsetzung liest unsere Bytes ──────────────────────
# Der Bytescan oben belegt, dass wir schreiben, was wir selbst lesen. Dass
# die Erweiterung auch als `server_name` ANKOMMT und den richtigen Namen
# traegt, sagt nur eine Gegenstelle. `openssl s_server -trace` benennt die
# Erweiterungen selbst — gegen `-msg` waere es Hexdeutung von Hand.
#
# Nur x86: dieser Teil braucht Sockets, und `sys_socket` ist auf arm64 und
# riscv64 nicht behandelt (gemessen: "arm64: Builtin-ID 48 wird im
# Linux-Zweig nicht behandelt"). Die Portabilitaetsfrage beantwortet darum
# Teil 1 am Erzeugnis, nicht dieser Teil.
if ! command -v openssl >/dev/null 2>&1; then
  echo "    SKIP Gegenprobe gegen OpenSSL: openssl fehlt"
else
  mkdir -p "$TMP/certs"
  ( cd "$TMP/certs"
    openssl req -x509 -newkey rsa:2048 -keyout ca.key -out ca.pem -days 365 \
      -nodes -subj "/CN=SNI 2649 CA" \
      -addext "basicConstraints=critical,CA:TRUE" \
      -addext "keyUsage=critical,keyCertSign"
    openssl req -newkey rsa:2048 -keyout key.pem -out leaf.csr -nodes \
      -subj "/CN=pruefhost.example"
    printf 'subjectAltName=DNS:pruefhost.example\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nbasicConstraints=critical,CA:FALSE\n' > ext.cnf
    openssl x509 -req -in leaf.csr -CA ca.pem -CAkey ca.key -sha256 -days 365 \
      -extfile ext.cnf -out cert.pem
  ) > "$TMP/openssl.log" 2>&1

  if [ ! -s "$TMP/certs/cert.pem" ]; then
    echo "    SKIP Gegenprobe: openssl erzeugte kein Zertifikat"
  else
    cat > "$TMP/cli.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.string;
import std.alloc;
import std.fs;
import std.net.socket;
import std.crypto.der;
import std.crypto.x509;
import std.net.tls13;

fn main(): int64 {
    var port: int64 := StrToInt(GetArg(1) as pchar);
    var caPfad: pchar := GetArg(2) as pchar;
    var host: pchar := "pruefhost.example"c;
    var pem: int64 := alloc(8192);
    var pn: int64 := ReadFile(caPfad, pem as pchar, 8191);
    if (pn <= 0) { PrintLn("CA-NICHT-LESBAR"); return 1; }
    var dCa: int64 := alloc(8192);
    var lCa: int64 := PemDekodiere(pem, pn, "CERTIFICATE"c as int64, 11, dCa, 4096);
    if (lCa <= 0) { PrintLn("CA-NICHT-DEKODIERBAR"); return 1; }
    var trust: int64 := alloc(16); poke64(trust, dCa); poke64(trust + 8, lCa);

    var cfg: int64 := alloc(TlsConfigGroesse());
    TlsConfigNeu(cfg, 2);
    TlsConfigTrust(cfg, trust, 1);
    TlsConfigHost(cfg, host as int64, StrLen(host));
    TlsConfigKettePruefen(cfg, 1);
    TlsConfigZeit(cfg, 1800000000);

    var conn: TCPConn := TCPConnect(0x7F000001, port);
    var c: int64 := TlsNeu(cfg);
    var puf: int64 := alloc(32768);
    var runden: int64 := 0;
    while (!TlsFertig(c) && runden < 200) {
        var rc: int64 := TlsSchritt(c);
        if (rc < 0) { Print("ABGEWIESEN "); PrintInt(rc); PrintLn(""); return 2; }
        var m: int64 := TlsAusgabe(c, puf, 32768);
        if (m > 0) { TCPConnWrite(conn, puf as pchar, m); }
        if (!TlsFertig(c)) {
            var n: int64 := TCPConnRead(conn, puf as pchar, 32768);
            if (n <= 0) { PrintLn("VERBINDUNG-WEG"); return 3; }
            TlsFuetter(c, puf, n);
        }
        runden := runden + 1;
    }
    if (!TlsFertig(c)) { PrintLn("HANDSCHLAG-UNFERTIG"); return 4; }
    PrintLn("HANDSCHLAG-FERTIG");
    TlsSchliessen(c);
    var m2: int64 := TlsAusgabe(c, puf, 32768);
    if (m2 > 0) { TCPConnWrite(conn, puf as pchar, m2); }
    TCPConnClose(conn);
    return 0;
}
LYXEOF
    if ! ( cd "$ROOT" && timeout 900 "$LYXC" --std-path="$ROOT" "$TMP/cli.lyx" \
             -o "$TMP/cli" ) > "$TMP/log_cli" 2>&1; then
      no "Gegenprobe: Client uebersetzt" "$(grep -m1 -i error "$TMP/log_cli")"
    else
      P=19700
      while ss -ltn 2>/dev/null | grep >/dev/null -c ":$P "; do P=$((P+1)); done
      # stdin des Servers bleibt ueber eine FIFO offen. Bei EOF beendet
      # `s_server` sich sofort ("DONE", 0 accepts) — dann misst man das
      # Geschirr statt der Unit. Dieselbe Form wie in
      # tests/tls13_interop_openssl_test.sh.
      rm -f "$TMP/fifo"; mkfifo "$TMP/fifo"
      openssl s_server -accept "$P" -cert "$TMP/certs/cert.pem" \
        -key "$TMP/certs/key.pem" -tls1_3 -trace < "$TMP/fifo" \
        > "$TMP/srv.txt" 2>&1 &
      SPID=$!
      ( printf 'pong\n'; sleep 20 ) > "$TMP/fifo" &
      i=0
      while [ "$i" -lt 60 ]; do
        ss -ltn 2>/dev/null | grep >/dev/null -c ":$P " && break
        sleep 0.1; i=$((i+1))
      done
      aus="$(timeout 60 "$TMP/cli" "$P" "$TMP/certs/ca.pem" 2>&1)"
      sleep 0.5
      kill "$SPID" 2>/dev/null; SPID=""

      if printf '%s' "$aus" | grep >/dev/null -c 'HANDSCHLAG-FERTIG'; then
        ok "Gegenprobe: Handschlag gegen openssl s_server steht"
      else
        no "Gegenprobe: Handschlag" "$(printf '%s' "$aus" | tr '\n' ' ' | head -c 90)"
      fi
      if grep -q 'extension_type=server_name' "$TMP/srv.txt"; then
        ok "Gegenprobe: OpenSSL liest die Erweiterung als server_name"
      else
        no "Gegenprobe: server_name" "nicht im Trace — $(grep -c 'extension_type' "$TMP/srv.txt") Erweiterungen gelesen"
      fi
      if grep -q 'pruefhost.example' "$TMP/srv.txt"; then
        ok "Gegenprobe: der uebertragene Name ist der eingestellte"
      else
        no "Gegenprobe: Name" "'pruefhost.example' steht nicht im Trace"
      fi
    fi
  fi
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
