#!/bin/bash
# #2872: `grep -i crc32 src/backend/arm64/emit_arm64.lyx` war leer -- der Baum
# rechnete CRC durchgehend in Software, obwohl AArch64 BEIDE Varianten im
# Befehlssatz hat und FEAT_CRC32 ab Armv8.1 Pflicht ist:
#
#   CRC32B/H/W/X      0x04C11DB7   IEEE 802.3 (zlib, gzip, PNG, ZIP)
#   CRC32CB/CH/CW/CX  0x1EDC6F41   Castagnoli (iSCSI, SCTP, ext4)
#
# Auf x86 rechnet der SSE4.2-Befehl nur Castagnoli; dieses Issue beschleunigt
# auf ARM also den VORHANDENEN Code und bringt crc32c als zweiten Namen.
#
# Geprueft wird:
#  * BEIDE Prueffwerte nebeneinander, damit die Variantenverwechslung nicht
#    zurueckkommt (sie war schon ein Bug: PR #799, falsche CRC-Variante in
#    std/zlib.lyx).
#  * Bitgleichheit gegen die Softwaretabelle des Bestands (PartCrc32) ueber die
#    Laengen 0, 1, 7, 8, 9, 15, 16, 17 -- CRC32X ist EIN SCHRITT ueber acht
#    Byte, und die Randbehandlung (Vorbelegung, Restbytes, Endkomplement) ist
#    genau die Stelle, an der Implementierungen auseinanderlaufen.
#  * Beide Seiten am Erzeugnis (#1823): MIT Zusage stehen crc32x/crc32cx im
#    Disassemblat, OHNE Zusage entsteht gar kein Erzeugnis (lauter Abbruch).
#
# qemu taugt, weil nur Korrektheit geprueft wird. Keine Zahl ist eine
# Zeitaussage.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
# #2048: Emulatorname EINMAL ueber den Helfer, nicht selbst gesucht
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

if [ -z "$QEMU_ARM64" ]; then echo "SKIP: qemu-aarch64 fehlt"; exit 0; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/crc.lyx" <<'LYX'
import std.cpu.crc32_arm;
import std.fs.part;
import std.io;

// Unabhaengige Softwarefassung von CRC-32C: bitweise, ohne Tabelle, mit dem
// gespiegelten Polynom 0x82F63B78. Absichtlich NICHT aus dem Bestand kopiert
// -- der Bestand rechnet 802.3, und eine Kopie davon wuerde die Verwechslung
// nur spiegeln.
fn crc32c_sw(daten: int64, len: int64): int64 {
  var c: int64 := 4294967295;
  var i: int64 := 0;
  while (i < len) {
    c := c ^ peek8(daten + i);
    var b: int64 := 0;
    while (b < 8) {
      var u: int64 := c & 1;
      c := (c >> 1) & 2147483647;
      if (u != 0) { c := c ^ 2197175160; }
      b := b + 1;
    }
    i := i + 1;
  }
  return (c ^ 4294967295) & 4294967295;
}

fn main(): int64 {
  var p: pchar := "123456789"c;
  PrintStr("PRUEF "); Print(Crc32ArmHw(p as int64, 9));
  PrintStr(" "); Print(Crc32cArmHw(p as int64, 9)); PrintStr("\n");

  // Ein Puffer mit unterscheidbaren Bytes; die Laengen sind die Randfaelle der
  // Acht-Byte-Schritte.
  var buf: int64 := alloc(64) as int64;
  var i: int64 := 0;
  while (i < 64) { poke8(buf + i, (i * 37 + 11) & 255); i := i + 1; }

  var laengen: int64 := alloc(64) as int64;
  poke64(laengen + 0,  0); poke64(laengen + 8,  1);
  poke64(laengen + 16, 7); poke64(laengen + 24, 8);
  poke64(laengen + 32, 9); poke64(laengen + 40, 15);
  poke64(laengen + 48, 16); poke64(laengen + 56, 17);
  var k: int64 := 0;
  while (k < 8) {
    var n: int64 := peek64(laengen + k * 8);
    PrintStr("LEN "); Print(n);
    PrintStr(" "); Print(Crc32ArmHw(buf, n));
    PrintStr(" "); Print(PartCrc32(buf, n));
    PrintStr(" "); Print(Crc32cArmHw(buf, n));
    PrintStr(" "); Print(crc32c_sw(buf, n));
    PrintStr("\n");
    k := k + 1;
  }
  PrintStr("VORHANDEN "); Print(Crc32ArmHwVorhanden()); PrintStr("\n");
  return 0;
}
LYX

# ── Mit Zusage: uebersetzen, Befehle am Erzeugnis lesen ─────────────────────
if ! "$LYXC" --std-path="$REPO" --target=arm64 --target-cpu=+crc "$T/crc.lyx" -o "$T/crc_a64" > "$T/l.log" 2>&1; then
  echo "FAIL: Uebersetzung mit +crc scheitert: $(grep -m1 -i error "$T/l.log")"; exit 1
fi
if command -v aarch64-linux-gnu-objdump >/dev/null 2>&1; then
  # -D -b binary: das Lyx-Erzeugnis hat keine Sektionen, objdump -d meldet 0.
  dis=$(aarch64-linux-gnu-objdump -D -b binary -m aarch64 "$T/crc_a64" 2>/dev/null)
  for m in crc32x crc32b crc32cx crc32cb; do
    if printf '%s' "$dis" | grep -qE "\b$m\b"; then pr ok "$m steht im Erzeugnis"; else pr no "$m fehlt im Erzeugnis"; fi
  done
else
  echo "SKIP(teil): aarch64-linux-gnu-objdump fehlt"
fi

# ── Ohne Zusage: LAUTER Abbruch, kein Erzeugnis ─────────────────────────────
# Ein Test, der nur die Anwesenheit mit Zusage prueft, waere auch von "emittiert
# immer" erfuellt (#1823).
rm -f "$T/crc_nogate"
if "$LYXC" --std-path="$REPO" --target=arm64 "$T/crc.lyx" -o "$T/crc_nogate" > "$T/l2.log" 2>&1; then
  pr no "ohne --target-cpu=+crc wurde uebersetzt -- die Zusage waere wirkungslos"
else
  if grep -q "braucht +crc" "$T/l2.log"; then pr ok "ohne Zusage: lauter Abbruch mit Begruendung"; else pr no "ohne Zusage abgebrochen, aber ohne Ursache: $(head -2 "$T/l2.log")"; fi
fi
if [ -s "$T/crc_nogate" ]; then pr no "ohne Zusage entstand trotzdem ein Erzeugnis"; else pr ok "ohne Zusage entsteht kein Erzeugnis"; fi

# ── Werte ───────────────────────────────────────────────────────────────────
out=$( ( ulimit -v 4000000; timeout 60 "$QEMU_ARM64" -L /usr/aarch64-linux-gnu -cpu max "$T/crc_a64" ) 2>/dev/null )
pz=$(printf '%s\n' "$out" | awk '$1=="PRUEF"{print $2, $3}')
# 0xCBF43926 = 3421780262 (802.3), 0xE3069283 = 3808858755 (CRC-32C).
# Beide nebeneinander, damit kein Test "einen davon" bestaetigt.
if [ "$pz" = "3421780262 3808858755" ]; then
  pr ok "\"123456789\": 0xCBF43926 (802.3) UND 0xE3069283 (CRC-32C)"
else
  pr no "\"123456789\": gemessen '$pz', erwartet '3421780262 3808858755'"
fi

while read -r tag n hw sw hwc swc; do
  [ "$tag" = "LEN" ] || continue
  if [ "$hw" = "$sw" ]; then pr ok "Laenge $n: 802.3 Hardware == Softwaretabelle ($hw)"; else pr no "Laenge $n: 802.3 Hardware $hw != Software $sw"; fi
  if [ "$hwc" = "$swc" ]; then pr ok "Laenge $n: CRC-32C Hardware == Bitrechnung ($hwc)"; else pr no "Laenge $n: CRC-32C Hardware $hwc != Software $swc"; fi
  if [ "$n" != "0" ] && [ "$hw" = "$hwc" ]; then pr no "Laenge $n: beide Varianten liefern denselben Wert -- eine der beiden rechnet die falsche"; fi
done <<< "$out"

if [ "$(printf '%s\n' "$out" | awk '$1=="VORHANDEN"{print $2}')" = "1" ]; then
  pr ok "Crc32ArmHwVorhanden() meldet unter -cpu max 1"
else
  pr no "Crc32ArmHwVorhanden() meldet $(printf '%s\n' "$out" | awk '$1=="VORHANDEN"{print $2}')"
fi

# ── Gegenrichtung: CPU ohne FEAT_CRC32 ──────────────────────────────────────
# qemu trennt das ueber -cpu cortex-a53 nicht (HWCAP_CRC32 ist dort gesetzt),
# der Rueckfallnachweis ist deshalb die Erkennung selbst, nicht die Ausfuehrung.
a53=$( ( ulimit -v 4000000; timeout 60 "$QEMU_ARM64" -L /usr/aarch64-linux-gnu -cpu cortex-a53 "$T/crc_a64" ) 2>/dev/null | awk '$1=="PRUEF"{print $2, $3}')
if [ "$a53" = "3421780262 3808858755" ]; then
  pr ok "cortex-a53 rechnet dieselben Werte (FEAT_CRC32 ist ab Armv8.1 Pflicht)"
else
  pr no "cortex-a53: '$a53'"
fi

# ── x86: der Name scheitert LAUT, statt still etwas anderes zu rechnen ──────
# Eine falsch gerechnete Pruefsumme faellt nicht beim Rechnen auf, sondern wenn
# ein fremdes Programm die Datei liest.
# Auf x86 UEBERSETZT die Unit (sonst waere sie nicht importierbar, #1272), aber
# der Aufruf endet LAUT: Meldung nach stderr und rc 1, wie der Panikzweig in
# ir_lower auf riscv/arm-cm/xtensa. Keine ausgerechnete Ersatzfassung -- eine
# still falsch gerechnete Pruefsumme faellt erst auf, wenn ein fremdes Programm
# die Datei liest.
if "$LYXC" --std-path="$REPO" "$T/crc.lyx" -o "$T/crc_x86" > "$T/l3.log" 2>&1; then
  pr ok "x86-64 uebersetzt die Unit (importierbar, #1272)"
  xrc=0
  xout=$( ( ulimit -v 2000000; timeout 60 "$T/crc_x86" ) 2>&1 ) || xrc=$?
  if [ "$xrc" -ne 0 ] && printf '%s' "$xout" | grep -q "nur auf AArch64"; then
    pr ok "x86-64: der Aufruf bricht laut ab (rc $xrc, Meldung nennt die Ursache)"
  else
    pr no "x86-64: rc $xrc, Ausgabe '$(printf '%s' "$xout" | head -1)' -- womit wurde dort gerechnet?"
  fi
else
  pr no "x86-64 uebersetzt die Unit nicht: $(grep -m1 -i error "$T/l3.log")"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: CRC32 in Hardware, beide Varianten, gegen Software bitgleich, Gate beidseitig (#2872)"
