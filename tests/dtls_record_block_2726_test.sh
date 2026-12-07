#!/usr/bin/env bash
# #2726  DtlsRecordLesen schrieb 42496 Byte HINTER das Ende seines Zustands.
#
#        Die zwei Fruehdaten-Felder standen im HANDSCHLAG-Block
#        (DH_EDGELESEN = D_SIZE + 42488, DH_EDFLAG = D_SIZE + 42496),
#        geschrieben wurden sie aber von der RECORD-Schicht: am Ende JEDES
#        geoeffneten Records. Ein Zustand aus DtlsNeu ist nur D_SIZE gross --
#        der Zugriff lag also weit hinter der Allokation, und nicht in einem
#        Randfall, sondern bei jedem gelesenen Record.
#
#        Sichtbar wurde das als DREI verschiedene Dinge, weil es von der
#        Heap-Lage abhaengt. Gemessen am Programm aus
#        tests/dtls13_cid_reassemblierung_2693_test.sh, ohne jeden
#        Adressraum-Deckel, je 25 Laeufe:
#
#          qemu-arm64    6/25 rot   SIGSEGV (Adresse ausserhalb der Abbildung)
#          qemu-riscv64  5/25 rot   falscher Record-Inhalt (Nachbarallokation)
#          x86_64        0/25       dort ist hinter dem Block Luft
#
#        Das Issue hielt es fuer einen Umgebungsunterschied des CI-Laeufers
#        ("lokal nicht reproduzierbar") -- es war lokal reproduzierbar, nur
#        nicht in einem einzelnen Lauf. Nach dem Fix: 0 von 40 je Ziel.
#
# Geprueft wird in BEIDE Richtungen:
#   1. STRUKTURELL, dass die Record-Schicht keine Handschlag-Felder mehr
#      anfasst. Das ist die Regel, die der Fehler verletzt hat: wer in einen
#      Block schreibt, dessen Felder muessen IN diesem Block liegen.
#   2. AM VERHALTEN, dass das Programm wiederholt durchlaeuft. Ein einzelner
#      Lauf war auch VOR dem Fix in drei von vier Faellen gruen -- eine
#      Wiederholung ist hier also kein Luxus, sondern die Messung selbst.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
U="$ROOT/std/net/dtls13.lyx"

# ── 1) Die Record-Schicht fasst keine DH_*-Felder an
#
# Abgegrenzt auf DtlsRecordLesen/DtlsRecordSchreiben: der Handschlag selbst
# DARF seine Felder benutzen, er besitzt den groesseren Block.
for fn in DtlsRecordLesen DtlsRecordSchreiben; do
  von=$(grep -n "^pub fn $fn" "$U" | head -1 | cut -d: -f1)
  if [ -z "$von" ]; then bad "$fn nicht gefunden"; continue; fi
  bis=$(awk -v s="$von" 'NR>s && /^}/ {print NR; exit}' "$U")
  treffer=$(sed -n "${von},${bis}p" "$U" | grep -oE "DH_[A-Z_0-9]+" | sort -u | tr '\n' ' ')
  if [ -z "$treffer" ]; then
    ok "$fn fasst kein Handschlag-Feld an (Zeilen $von..$bis)"
  else
    bad "$fn schreibt/liest Handschlag-Felder: $treffer -- genau das war #2726"
  fi
done

# ── 2) Die Fruehdaten-Felder liegen INNERHALB von D_SIZE
#
# Gegenprobe zur ersten Pruefung: die waere auch erfuellt, wenn die Felder
# unter anderem Namen weiter hinter dem Block laegen.
ed=$(grep -oE "^con D_EDGELESEN: *int64 := [0-9]+" "$U" | grep -oE "[0-9]+$")
ef=$(grep -oE "^con D_EDFLAG: *int64 := [0-9]+" "$U" | grep -oE "[0-9]+$")
ds=$(grep -oE "^con D_SIZE: *int64 := [0-9]+" "$U" | grep -oE "[0-9]+$")
if [ -n "$ed" ] && [ -n "$ef" ] && [ -n "$ds" ]; then
  if [ "$ed" -lt "$ds" ] && [ "$ef" -lt "$ds" ] && [ $((ef + 8)) -le "$ds" ]; then
    ok "die Fruehdaten-Felder liegen in D_SIZE ($ed, $ef < $ds)"
  else
    bad "Fruehdaten-Felder ausserhalb von D_SIZE: $ed/$ef gegen $ds"
  fi
else
  bad "die Offsets sind nicht ablesbar (D_EDGELESEN/D_EDFLAG/D_SIZE)"
fi

# ── 3) Am Verhalten: das Programm laeuft wiederholt durch
#
# Dasselbe Programm wie in tests/dtls13_cid_reassemblierung_2693_test.sh,
# hier aber WIEDERHOLT. Vor dem Fix war die Wahrscheinlichkeit, in 15 Laeufen
# mindestens einmal rot zu werden, auf arm64 bei ueber 98 %.
LAEUFE="${DTLS2726_LAEUFE:-15}"
cat > "$T/r.lyx" <<'LYX'
import std.net.dtls13;
import std.io;
fn main(): int64 {
  var cfg: int64 := alloc(256);
  var z: int64 := DtlsNeu(cfg);
  if (z == 0) { PrintLn("kein zustand"); return 2; }
  var sch: int64 := alloc(64);
  var si: int64 := 0;
  while (si < 64) { poke8(sch + si, 0x40 + si); si := si + 1; }
  // Schreib- und Leseschluessel GLEICH, damit derselbe Zustand seinen eigenen
  // Record wieder oeffnet -- wortgleich uebernommen aus
  // tests/dtls13_cid_reassemblierung_2693_test.sh, nicht neu erfunden.
  DtlsSchluesselSetzen(z, 1, 2, sch, 32, 16, 1);
  DtlsSchluesselSetzen(z, 2, 2, sch, 32, 16, 1);
  var cid: int64 := alloc(8);
  poke8(cid + 0, 0xA0); poke8(cid + 1, 0xA7);
  DtlsCidEigenSetzen(z, cid, 2);
  DtlsCidPeerSetzen(z, cid, 2);
  var daten: int64 := alloc(64);
  var di: int64 := 0;
  while (di < 40) { poke8(daten + di, (di * 7) & 0xFF); di := di + 1; }
  var out: int64 := alloc(4096);
  var ein: int64 := alloc(4096);
  var typO: int64 := alloc(8);
  var verbr: int64 := alloc(8);
  var k: int64 := 0;
  while (k < 8) {
    var l: int64 := DtlsRecordSchreiben(z, 23, daten, 40, out, 4096);
    if (l <= 0) { PrintStr("schreiben "); PrintInt(l); PrintLn(""); return 5; }
    var g: int64 := DtlsRecordLesen(z, out, l, typO, ein, 4096, verbr);
    if (g <= 0) { PrintStr("lesen "); PrintInt(g); PrintLn(""); return 6; }
    var i: int64 := 0;
    while (i < 40) {
      if ((peek8(ein + i) & 0xFF) != (peek8(daten + i) & 0xFF)) { PrintLn("inhalt"); return 7; }
      i := i + 1;
    }
    k := k + 1;
  }
  PrintLn("OK");
  return 0;
}
LYX
for zielpaar in "x86_64:" "arm64:$QEMU_ARM64" "riscv:$QEMU_RISCV64"; do
  ziel="${zielpaar%%:*}"; emu="${zielpaar#*:}"
  flag=""; [ "$ziel" != "x86_64" ] && flag="--target=$ziel"
  if [ "$ziel" != "x86_64" ] && [ -z "$emu" ]; then
    bad "$ziel: kein Emulator -- die WIRKUNG wurde nicht gemessen"
    continue
  fi
  if ! ( cd "$T" && timeout 600 "$LYXC" $flag --std-path="$ROOT" r.lyx -o "r_$ziel" ) > "$T/b_$ziel.log" 2>&1; then
    bad "$ziel uebersetzt nicht: $(grep -im1 error "$T/b_$ziel.log")"
    continue
  fi
  rot=0; erste=""
  for i in $(seq 1 "$LAEUFE"); do
    aus="$( cd "$T" && ulimit -c 0; timeout 120 $emu "./r_$ziel" 2>&1 )"
    rc=$?
    rm -f "$T"/qemu_*.core
    if [ "$rc" -ne 0 ] || [ "$aus" != "OK" ]; then
      rot=$((rot+1))
      [ -z "$erste" ] && erste="Lauf $i: rc=$rc '$(printf '%s' "$aus" | tail -1 | cut -c1-60)'"
    fi
  done
  if [ "$rot" -eq 0 ]; then
    ok "$ziel: $LAEUFE Laeufe, jeder gruen (Record geschrieben und wieder gelesen)"
  else
    bad "$ziel: $rot von $LAEUFE rot -- $erste"
  fi
done

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: die Record-Schicht bleibt in ihrem Block, und das Erzeugnis laeuft wiederholt (#2726)"
