#!/usr/bin/env bash
# tests/dtls13_gruppen_3828_test.sh — #3828: supported_groups im DTLS-ClientHello.
# dtls13 uebergab TkGruppenAnzahl() (=3) als MASKE; 3 = 0b011 nennt nur X25519
# und P-256, secp384r1 (Bit 2) fehlte. Gemessen am Erzeugnis: die Gruppenliste
# des ersten ClientHello, in der Rangfolge der Konfiguration. Beide Seiten:
# ohne Einschraenkung drei Gruppen, mit DtlsNurGruppe genau die eine.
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

fn lu16(a: int64): int64 { return ((peek8(a) & 0xFF) << 8) | (peek8(a + 1) & 0xFF); }

fn gruppen(nur: int64): int64 {
  var cfg: int64 := alloc(TlsConfigGroesse());
  TlsConfigNeu(cfg, 2);
  TlsConfigZeit(cfg, 1800000000);
  var z: int64 := DtlsHandschlagNeu(cfg, 2);
  if (z == 0) { return 1; }
  if (nur != 0) { if (!DtlsNurGruppe(z, nur)) { return 2; } }
  var aus: int64 := alloc(32768);
  var n: int64 := DtlsSchritt(z, aus, 32768, 1400, 1000);
  if (n <= 0) { return 3; }
  var b: int64 := aus + 13 + 12;
  var p: int64 := 2 + 32;
  p := p + 1 + (peek8(b + p) & 0xFF);
  p := p + 1 + (peek8(b + p) & 0xFF);
  p := p + 2 + lu16(b + p);
  p := p + 1 + (peek8(b + p) & 0xFF);
  var ende: int64 := p + 2 + lu16(b + p);
  p := p + 2;
  while (p + 4 <= ende) {
    var t: int64 := lu16(b + p);
    var l: int64 := lu16(b + p + 2);
    if (t == 10) {
      var k: int64 := 0;
      var q: int64 := p + 6;
      while (k < lu16(b + p + 4)) {
        Print("grp "); PrintInt(lu16(b + q + k)); PrintLn("");
        k := k + 2;
      }
    }
    p := p + 4 + l;
  }
  return 0;
}

fn main(): int64 {
  PrintLn("lauf alle");
  var r: int64 := gruppen(0);
  if (r != 0) { Print("rc "); PrintInt(r); PrintLn(""); return 1; }
  PrintLn("lauf nur384");
  r := gruppen(24);
  if (r != 0) { Print("rc "); PrintInt(r); PrintLn(""); return 1; }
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
alle="$(sed -n '/^lauf alle/,/^lauf nur384/p' "$TMP/aus.txt" | grep '^grp ' | cut -d' ' -f2 | tr '\n' ' ')"
nur="$(sed -n '/^lauf nur384/,$p' "$TMP/aus.txt" | grep '^grp ' | cut -d' ' -f2 | tr '\n' ' ')"
# Rangfolge: X25519MLKEM768 (4588, seit #3891), X25519 (29), P-256 (23), P-384 (24)
[ "$alle" = "4588 29 23 24 " ] && ok "ohne Einschraenkung: 4588 29 23 24" || bad "Gruppenliste" "ist '$alle', soll '4588 29 23 24 '"
[ "$nur" = "24 " ] && ok "nur P-384: genau 24" || bad "nur P-384" "ist '$nur', soll '24 '"
echo; echo "Ergebnis: $P PASS, $F FAIL"
[ "$F" = 0 ] || exit 1
