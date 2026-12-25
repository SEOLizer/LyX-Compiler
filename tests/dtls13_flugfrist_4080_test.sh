#!/usr/bin/env bash
# tests/dtls13_flugfrist_4080_test.sh -- #4080: die Wiederholung in DtlsSchritt schreibt Frist und
# Zaehler fort. Vorher kehrte sie mit DE_PUFFER davor zurueck: Dauerwiederholung, nie aufgegeben.
# Gemessen: Senden (0/1) je Uhrzeit, Aufgeben nach der Grenze, Zahl der Wiederholungen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/d.lyx" <<'EOF'
import std.io;
import std.net.dtls13;
import std.net.tls_config;
fn main(): int64 {
  var cfg: int64 := alloc(TlsConfigGroesse()); TlsConfigNeu(cfg, 2);
  var cl: int64 := DtlsHandschlagNeu(cfg, 2);
  DtlsFristen(cl, 100, 800, 3);
  var o: int64 := alloc(32768);
  PrintInt(DtlsSchritt(cl, o, 32768, 1200, 1000) > 0); PrintLn("");
  PrintInt(DtlsSchritt(cl, o, 32768, 1200, 1050)); PrintLn("");
  PrintInt(DtlsSchritt(cl, o, 32768, 1200, 1200) > 0); PrintLn("");
  PrintInt(DtlsSchritt(cl, o, 32768, 1200, 1201)); PrintLn("");
  var t: int64 := 3000; var i: int64 := 0; var r: int64 := 1;
  while (i < 6 && r >= 0) { r := DtlsSchritt(cl, o, 32768, 1200, t); t := t + 2000; i := i + 1; }
  PrintInt(r < 0); PrintLn("");
  PrintInt(DtlsZaehlerWiederholungen(cl)); PrintLn("");
  return 0;
}
EOF
"$LYXC" "$TMP/d.lyx" --std-path="$ROOT" -o "$TMP/d" >"$TMP/c.log" 2>&1 || { echo "FAIL uebersetzt nicht"; grep -i error "$TMP/c.log"; exit 1; }
got="$(ulimit -v 2000000; timeout 60 "$TMP/d")"
want=$'1\n0\n1\n0\n1\n3'
if [ "$got" = "$want" ]; then echo "PASS Frist und Zaehler"; exit 0; fi
echo "FAIL: '$got' statt '$want'"; exit 1
