#!/usr/bin/env bash
# tests/std_stubs_3356_test.sh — Sammelliste #3356: jede Fundstelle einzeln.
#
# Je Funktion wird die WIRKUNG am Erzeugnis gemessen, beide Seiten:
#   DNSPrintIPV6        acht Gruppen in Hex, Sollwerte von Hand gerechnet
#   SNMPSetOIDSubId     Wert landet im richtigen 8-Byte-Feld, Nachbarn unberuehrt;
#                       ASN1EncodeOID liest die Werte (311 > 255 bleibt erhalten)
#   GroupSetState       Bit gesetzt, dann wieder geloescht
#   PdfEndXObject       gueltiges Handle 0, ungueltige Handles -1
#   datetime %f         000000 (Zeitstempel ist ganzzahlig, also exakt), %S unveraendert
#   hl7 ACK MSH-10      eigene Zahl statt "ACK", MSA-2 echo der eingehenden ID
#   SvgFeColorMatrix    saturate schreibt, matrix und unbekannter Typ -1
# Entfernt (keine Aufrufer): TimerLoop, SvgGradientSpread, MongoPool. Dafuer
# prueft der Test, dass die Namen nicht mehr definiert sind.
# Progressive JPEG: seit #3371 dekodiert (tests/image_jpeg_prog_3371_test.sh).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# übersetzen und laufen lassen: prog NAME DATEI -> Ausgabe nach $TMP/NAME.out
lauf() {
  if (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1") >"$TMP/$1.log" 2>&1; then
    (ulimit -v 4000000; timeout 20 "$TMP/$1" > "$TMP/$1.out" 2>&1)
    return 0
  fi
  echo "compile $1: $(grep -i error "$TMP/$1.log" | head -1)" > "$TMP/$1.out"
  return 1
}

# --- DNSPrintIPV6 ------------------------------------------------------------
cat > "$TMP/dns.lyx" <<'EOF'
import std.net.dns;
import std.io;
fn adr(p: int64, b0: int64, b1: int64, b2: int64, b3: int64, b4: int64, b5: int64, b6: int64, b7: int64,
       b8: int64, b9: int64, b10: int64, b11: int64, b12: int64, b13: int64, b14: int64, b15: int64): void {
  poke8(p, b0); poke8(p+1, b1); poke8(p+2, b2); poke8(p+3, b3); poke8(p+4, b4); poke8(p+5, b5);
  poke8(p+6, b6); poke8(p+7, b7); poke8(p+8, b8); poke8(p+9, b9); poke8(p+10, b10); poke8(p+11, b11);
  poke8(p+12, b12); poke8(p+13, b13); poke8(p+14, b14); poke8(p+15, b15);
}
fn main(): int64 {
  var p: int64 := alloc(16);
  adr(p, 0x20, 0x01, 0x0d, 0xb8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1);
  DNSPrintIPV6(p); Print("\n");
  adr(p, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
  DNSPrintIPV6(p); Print("\n");
  adr(p, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff);
  DNSPrintIPV6(p); Print("\n");
  adr(p, 0x0a, 0x0b, 0, 0, 0, 0x0c, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
  DNSPrintIPV6(p); Print("\n");
  return 0;
}
EOF

# --- SNMPSetOIDSubId ---------------------------------------------------------
cat > "$TMP/snmp.lyx" <<'EOF'
import std.net.snmp;
import std.io;
fn main(): int64 {
  var oid: int64 := SNMPCreateOID(3);
  poke64(oid, 0); poke64(oid + 8, 0); poke64(oid + 16, 0);
  SNMPSetOIDSubId(oid, 1, 7);
  SNMPSetOIDSubId(oid, 2, 311);
  PrintLn(peek64(oid));
  PrintLn(peek64(oid + 8));
  PrintLn(peek64(oid + 16));
  return 0;
}
EOF

# --- SNMP: OID-Kodierung ueber den Setter (Gegenrechnung von Hand) -----------
# 1.3.6.1.4.1.311 nach X.690: 06 07 | 2B (=1*40+3) 06 01 04 01 | 82 37 (311 in
# zwei Gruppen, Fortsetzungsbit auf dem ersten Byte).
cat > "$TMP/asn.lyx" <<'EOF2'
import std.net.asn1;
import std.net.snmp;
import std.io;
fn main(): int64 {
  var oid: int64 := SNMPCreateOID(7);
  SNMPSetOIDSubId(oid, 0, 1); SNMPSetOIDSubId(oid, 1, 3); SNMPSetOIDSubId(oid, 2, 6);
  SNMPSetOIDSubId(oid, 3, 1); SNMPSetOIDSubId(oid, 4, 4); SNMPSetOIDSubId(oid, 5, 1);
  SNMPSetOIDSubId(oid, 6, 311);
  var buf: int64 := alloc(64);
  var n: int64 := ASN1EncodeOID(buf, 0, oid, 7);
  PrintInt(n); Print("\n");
  var i: int64 := 0;
  while (i < n) { PrintInt(peek8(buf + i)); Print(" "); i += 1; }
  Print("\n");
  return 0;
}
EOF2

# --- GroupSetState -----------------------------------------------------------
cat > "$TMP/grp.lyx" <<'EOF'
import std.lyxvision.group;
import std.io;
fn main(): int64 {
  var g: TGroup := GroupNew(0, 0, 10, 5);
  g.state := 0;
  var s1: TGroup := GroupSetState(g, 64, 1);
  PrintLn((s1.state & 64) / 64);
  var s2: TGroup := GroupSetState(s1, 64, 0);
  PrintLn((s2.state & 64) / 64);
  PrintLn(s2.dirtyLevel);
  return 0;
}
EOF

# --- PdfEndXObject -----------------------------------------------------------
cat > "$TMP/pdfx.lyx" <<'EOF'
import std.pdf;
import std.io;
fn main(): int64 {
  var doc: int64 := PdfNew();
  var h: int64 := PdfBeginXObject(doc, 100.0, 50.0);
  PrintLn(PdfEndXObject(doc, h));
  PrintLn(PdfEndXObject(doc, 5));
  PrintLn(PdfEndXObject(doc, 0));
  PrintLn(PdfEndXObject(doc, -2));
  return 0;
}
EOF

# --- datetime %f -------------------------------------------------------------
cat > "$TMP/dt.lyx" <<'EOF'
import std.datetime;
import std.io;
fn main(): int64 {
  var buf: int64 := alloc(64);
  PrintLn(Format(0, "%S", buf as pchar));
  var nf: int64 := Format(0, "%f", buf as pchar);
  poke8(buf + nf, 0);
  PrintLn(nf);
  Print(buf as pchar);
  Print("\n");
  return 0;
}
EOF

# --- hl7 ACK MSH-10 ----------------------------------------------------------
cat > "$TMP/hl7.lyx" <<'EOF'
import std.hl7.core;
import std.alloc;
import std.io;
fn main(): int64 {
  var body: int64 := "MSH|^~\\&|APP|FAC|RAPP|RFAC|20260101||ADT^A01|C001|P|2.5.1"c as int64;
  var msh: int64 := alloc(HL7_MSH_SIZE);
  var out: int64 := alloc(4096);
  Hl7MshParse(body as pchar, 57, msh);
  var n: int64 := Hl7AckWrite(msh, "AA", "OK", out, 4096);
  poke8(out + n, 0);
  Print(out as pchar);
  Print("\n");
  return 0;
}
EOF

# --- SvgFeColorMatrix --------------------------------------------------------
cat > "$TMP/svg.lyx" <<'EOF'
import std.svg;
import std.io;
fn main(): int64 {
  var doc: int64 := SvgNew(100.0, 100.0);
  var f: int64 := SvgFilterBegin(doc, "f", 0.0, 0.0, 1.0, 1.0);   // #3381: flt muss der offene Filter sein
  PrintLn(SvgFeColorMatrix(doc, f, "SourceGraphic", SVG_CM_SATURATE, 0.5));
  PrintLn(SvgFeColorMatrix(doc, f, "SourceGraphic", SVG_CM_MATRIX, 0.5));
  PrintLn(SvgFeColorMatrix(doc, f, "SourceGraphic", 9, 0.5));
  Print(SvgToString(doc));
  Print("\n");
  return 0;
}
EOF

if lauf asn; then
  z() { sed -n "$1p" "$TMP/asn.out"; }
  [ "$(z 1)" = 9 ] && ok "ASN1EncodeOID 1.3.6.1.4.1.311: 9 Byte" || no "ASN1 Laenge" "erhalten '$(z 1)'"
  [ "$(z 2)" = "6 7 43 6 1 4 1 130 55 " ] && ok "ASN1EncodeOID 1.3.6.1.4.1.311 = 06 07 2B 06 01 04 01 82 37 (dezimal 6 7 43 6 1 4 1 130 55)" || no "ASN1 Bytes" "erhalten '$(z 2)'"
else no "asn-Lauf" "$(cat "$TMP/asn.out")"; fi

# --- Entfernte Namen ---------------------------------------------------------
gone() { # name datei
  if grep -q "^pub fn $1(\|^pub type $1 " "$2"; then no "$1 entfernt" "noch in $2 definiert"; else ok "$1 entfernt (keine Definition mehr)"; fi
}
gone TimerLoop "$ROOT/std/qt5_core.lyx"
gone SvgGradientSpread "$ROOT/std/svg/defs.lyx"
gone MongoPool "$ROOT/std/net/mongo.lyx"

# --- Auswertung ----------------------------------------------------------------
if lauf dns; then
  z() { sed -n "$1p" "$TMP/dns.out"; }
  [ "$(z 1)" = "2001:db8:0:0:0:0:0:1" ] && ok "DNSPrintIPV6 2001:0db8:...:0001 = 2001:db8:0:0:0:0:0:1" || no "DNSPrintIPV6 Adresse 1" "erhalten '$(z 1)'"
  [ "$(z 2)" = "0:0:0:0:0:0:0:0" ] && ok "DNSPrintIPV6 ::  = 0:0:0:0:0:0:0:0" || no "DNSPrintIPV6 Nulladresse" "erhalten '$(z 2)'"
  [ "$(z 3)" = "ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff" ] && ok "DNSPrintIPV6 ffff... = ffff:...:ffff (Hex, nicht Dezimal)" || no "DNSPrintIPV6 ffff" "erhalten '$(z 3)'"
  [ "$(z 4)" = "a0b:0:c:0:0:0:0:0" ] && ok "DNSPrintIPV6 ohne fuehrende Nullen" || no "DNSPrintIPV6 Nullen" "erhalten '$(z 4)'"
fi
if lauf snmp; then
  z() { sed -n "$1p" "$TMP/snmp.out"; }
  [ "$(z 1)" = 0 ] && ok "SNMPSetOIDSubId: Element 0 unberuehrt" || no "SNMP Element 0" "erhalten '$(z 1)'"
  [ "$(z 2)" = 7 ] && ok "SNMPSetOIDSubId(1, 7): Element 1 = 7" || no "SNMP Element 1" "erhalten '$(z 2)'"
  [ "$(z 3)" = 311 ] && ok "SNMPSetOIDSubId(2, 311): Element 2 = 311 (ueber 255)" || no "SNMP Element 2" "erhalten '$(z 3)'"
else no "SNMP-Lauf" "$(cat "$TMP/snmp.out")"; fi
if lauf grp; then
  z() { sed -n "$1p" "$TMP/grp.out"; }
  [ "$(z 1)" = 1 ] && ok "GroupSetState(64, enable): Bit gesetzt" || no "GroupSetState setzen" "erhalten '$(z 1)'"
  [ "$(z 2)" = 0 ] && ok "GroupSetState(64, disable): Bit geloescht" || no "GroupSetState loeschen" "erhalten '$(z 2)'"
  [ "$(z 3)" = 1 ] && ok "GroupSetState: dirtyLevel = dfVisual" || no "GroupSetState dirty" "erhalten '$(z 3)'"
else no "Group-Lauf" "$(cat "$TMP/grp.out")"; fi
if lauf pdfx; then
  z() { sed -n "$1p" "$TMP/pdfx.out"; }
  [ "$(z 1)" = 0 ] && ok "PdfEndXObject(gueltiges Handle) = 0" || no "PdfEndXObject gueltig" "erhalten '$(z 1)'"
  [ "$(z 2)" = -1 ] && ok "PdfEndXObject(Handle 5, unbekannt) = -1" || no "PdfEndXObject unbekannt" "erhalten '$(z 2)'"
  [ "$(z 3)" = -1 ] && ok "PdfEndXObject(Handle 0) = -1" || no "PdfEndXObject 0" "erhalten '$(z 3)'"
  [ "$(z 4)" = -1 ] && ok "PdfEndXObject(Handle -2, Index jenseits) = -1" || no "PdfEndXObject -2" "erhalten '$(z 4)'"
else no "PdfEndXObject-Lauf" "$(cat "$TMP/pdfx.out")"; fi
if lauf dt; then
  z() { sed -n "$1p" "$TMP/dt.out"; }
  [ "$(z 1)" = 2 ] && ok "datetime %S unveraendert (Laenge 2)" || no "datetime %S" "erhalten '$(z 1)'"
  [ "$(z 2)" = 6 ] && [ "$(z 3)" = 000000 ] && ok "datetime %f: 000000 (Zeitstempel ganzzahlig, exakt)" || no "datetime %f" "erhalten '$(z 2)' / '$(z 3)'"
else no "datetime-Lauf" "$(cat "$TMP/dt.out")"; fi
if lauf hl7; then
  ack="$(cat "$TMP/hl7.out")"
  echo "$ack" | grep -q "MSA|AA|C001" && ok "ACK: MSA-2 traegt die eingehende ID C001" || no "ACK MSA-2" "$ack"
  echo "$ack" | grep -q "|ACK|" && no "ACK MSH-10" "MSH-10 ist noch das Wort ACK: $ack" || ok "ACK: MSH-10 ist nicht mehr das Wort ACK"
  echo "$ack" | grep -qE "\|[0-9]{15,}\|" && ok "ACK: MSH-10 ist eine Zahl (Zeitstempel, >= 15 Stellen)" || no "ACK MSH-10 Zahl" "$ack"
else no "hl7-Lauf" "$(cat "$TMP/hl7.out")"; fi
if lauf svg; then
  z1() { sed -n "$1p" "$TMP/svg.out"; }
  [ "$(z1 1)" = 0 ] && ok "SvgFeColorMatrix saturate = 0" || no "SvgFeColorMatrix saturate" "erhalten '$(z1 1)'"
  [ "$(z1 2)" = -1 ] && ok "SvgFeColorMatrix matrix (20 Werte noetig) = -1" || no "SvgFeColorMatrix matrix" "erhalten '$(z1 2)'"
  [ "$(z1 3)" = -1 ] && ok "SvgFeColorMatrix unbekannter Typ = -1" || no "SvgFeColorMatrix unbekannt" "erhalten '$(z1 3)'"
  n="$(grep -o "feColorMatrix" "$TMP/svg.out" | wc -l)"
  [ "$n" = 1 ] && ok "SvgFeColorMatrix schreibt genau ein feColorMatrix (die abgewiesenen nicht)" || no "SvgFeColorMatrix Anzahl" "$n Elemente"
  grep -q 'type="saturate"' "$TMP/svg.out" && ok "saturate steht im Erzeugnis" || no "saturate fehlt" "$(cat "$TMP/svg.out")"
else no "svg-Lauf" "$(cat "$TMP/svg.out")"; fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
