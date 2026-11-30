#!/usr/bin/env bash
# tests/dtls13_cid_reassemblierung_2693_test.sh — #2693: Connection ID lesen
# und schreiben (RFC 9146) sowie MEHRERE Nachrichten gleichzeitig
# zusammensetzen (RFC 9147 §5.5).
#
# ── Was vorher war, gemessen ──────────────────────────────────────────────
# Bis 1.2.53A wies DtlsRecordLesen jeden Record mit CID ab (`if (hatCid)
# { return DE_FORMAT; }`) und DtlsHsFragmentEinspeisen fuehrte GENAU EINEN
# Nachrichtenplatz: ein Fragment mit anderer message_seq wurde verworfen und
# gezaehlt. Beides war benannt, nicht versteckt — aber beides ist
# Datenverlust, sobald eine Gegenstelle anders fragmentiert als wir.
#
# ── Warum beide Seiten gemessen werden ────────────────────────────────────
# Ein Test, der nur zeigt, dass ein Record MIT vereinbarter CID gelesen
# wird, waere auch von einer Fassung erfuellt, die die CID ueberspringt,
# ohne sie zu pruefen. Darum drei Gegenproben: ein Record mit CID ohne
# vereinbarte eigene CID wird abgewiesen, ein Record mit FREMDER CID wird
# abgewiesen, und eine Laenge ueber der Obergrenze wird beim Setzen
# abgelehnt statt gekappt.
#
# Fuer die Reassemblierung ist die entscheidende Messung nicht "beide
# Nachrichten kommen an", sondern dass sie GLEICHZEITIG in Arbeit waren:
# DtlsHsPlaetzeAktiv muss zwischen den Fragmenten 2 melden. Ohne diese Zahl
# ist verschraenktes Zusammensetzen nicht von nacheinander zu
# unterscheiden — und nacheinander ginge auch mit einem Platz.
#
# Gemessen auf allen drei Zielen, weil arm64 und riscv64 den IR-Weg gehen
# und x86_64 den AST-Weg: ein Fehler in der Offsetrechnung faellt nur so
# auf (vgl. #2686, #2687).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }

cat > "$TMP/cid.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.alloc;
import std.net.dtls13;

// Ein Handschlagfragment bauen: Typ, Gesamtlaenge, message_seq, Offset,
// Fragmentlaenge, dann die Byte. Genau die Gestalt aus RFC 9147 §5.2.
fn fragment(out: int64, typ: int64, gLen: int64, seq: int64,
            off: int64, fLen: int64, fuell: int64): int64 {
    poke8(out, typ);
    poke8(out + 1, (gLen >> 16) & 0xFF);
    poke8(out + 2, (gLen >> 8) & 0xFF);
    poke8(out + 3, gLen & 0xFF);
    poke8(out + 4, (seq >> 8) & 0xFF);
    poke8(out + 5, seq & 0xFF);
    poke8(out + 6, (off >> 16) & 0xFF);
    poke8(out + 7, (off >> 8) & 0xFF);
    poke8(out + 8, off & 0xFF);
    poke8(out + 9, (fLen >> 16) & 0xFF);
    poke8(out + 10, (fLen >> 8) & 0xFF);
    poke8(out + 11, fLen & 0xFF);
    var i: int64 := 0;
    while (i < fLen) { poke8(out + 12 + i, (fuell + off + i) & 0xFF); i := i + 1; }
    return 12 + fLen;
}

fn rumpfStimmt(p: int64, gLen: int64, fuell: int64): int64 {
    var i: int64 := 0;
    while (i < gLen) {
        if ((peek8(p + i) & 0xFF) != ((fuell + i) & 0xFF)) { return 0; }
        i := i + 1;
    }
    return 1;
}

fn main(): int64 {
    var cfg: int64 := alloc(256);
    var z: int64 := DtlsNeu(cfg);
    if (z == 0) { PrintLn("KEIN-ZUSTAND"); return 1; }
    var i: int64 := 0;

    // ── Teil 1: Connection ID ────────────────────────────────────────────
    var sch: int64 := alloc(64);
    i := 0;
    while (i < 64) { poke8(sch + i, 0x40 + i); i := i + 1; }
    // Schreib- und Leseschluessel GLEICH setzen, damit derselbe Zustand
    // seinen eigenen Record wieder oeffnen kann. Das ist kein echter
    // Handschlag, sondern die kuerzeste Form, die den Kopfaufbau prueft.
    DtlsSchluesselSetzen(z, 1, 2, sch, 32, 16, 1);
    DtlsSchluesselSetzen(z, 2, 2, sch, 32, 16, 1);

    var cid: int64 := alloc(8);
    i := 0;
    while (i < 8) { poke8(cid + i, 0xA0 + i); i := i + 1; }
    Print("cid-max "); PrintInt(DtlsCidMax()); PrintLn("");
    Print("cid-zu-lang-abgelehnt ");
    PrintInt(DtlsCidEigenSetzen(z, cid, DtlsCidMax() + 1) == false); PrintLn("");
    Print("cid-null-mit-laenge-abgelehnt ");
    PrintInt(DtlsCidEigenSetzen(z, 0, 4) == false); PrintLn("");

    var out: int64 := alloc(4096);
    var ein: int64 := alloc(4096);
    var typO: int64 := alloc(8);
    var verbr: int64 := alloc(8);
    var daten: int64 := alloc(64);
    i := 0;
    while (i < 40) { poke8(daten + i, 0x11 + i); i := i + 1; }

    // Ohne CID: der Kopf ist fuenf Byte.
    var l0: int64 := DtlsRecordSchreiben(z, 23, daten, 40, out, 4096);
    Print("ohne-cid-laenge "); PrintInt(l0); PrintLn("");
    Print("ohne-cid-c-bit "); PrintInt((peek8(out) >> 4) & 1); PrintLn("");

    // Mit CID: acht Byte mehr, C-Bit gesetzt, und derselbe Zustand liest
    // ihn wieder — die CID steht im AAD, also muss sie auf beiden Seiten
    // gleich eingerechnet werden.
    DtlsCidPeerSetzen(z, cid, 8);
    DtlsCidEigenSetzen(z, cid, 8);
    var l1: int64 := DtlsRecordSchreiben(z, 23, daten, 40, out, 4096);
    Print("mit-cid-laenge-differenz "); PrintInt(l1 - l0); PrintLn("");
    Print("mit-cid-c-bit "); PrintInt((peek8(out) >> 4) & 1); PrintLn("");
    Print("mit-cid-bytes-im-kopf ");
    PrintInt((peek8(out + 1) & 0xFF) == 0xA0 && (peek8(out + 8) & 0xFF) == 0xA7);
    PrintLn("");
    var g1: int64 := DtlsRecordLesen(z, out, l1, typO, ein, 4096, verbr);
    Print("mit-cid-gelesen "); PrintInt(g1); Print(" typ "); PrintInt(peek64(typO));
    Print(" verbraucht "); PrintInt(peek64(verbr) == l1); PrintLn("");
    Print("mit-cid-inhalt-gleich ");
    var gl: int64 := 1;
    i := 0;
    while (i < 40) { if ((peek8(ein + i) & 0xFF) != (peek8(daten + i) & 0xFF)) { gl := 0; } i := i + 1; }
    PrintInt(gl); PrintLn("");

    // Gegenprobe 1: FREMDE CID im Record -> abgewiesen.
    poke8(out + 1, 0x5A);
    Print("fremde-cid-abgewiesen ");
    PrintInt(DtlsRecordLesen(z, out, l1, typO, ein, 4096, verbr) < 0); PrintLn("");

    // Gegenprobe 2: CID im Record, aber keine eigene vereinbart -> abgewiesen.
    // Erst einen gueltigen Record bauen, DANN die eigene CID abschalten.
    var l2: int64 := DtlsRecordSchreiben(z, 23, daten, 40, out, 4096);
    DtlsCidEigenSetzen(z, cid, 0);
    Print("cid-ohne-vereinbarung-abgewiesen ");
    PrintInt(DtlsRecordLesen(z, out, l2, typO, ein, 4096, verbr) < 0); PrintLn("");
    Print("cid-laengen-getrennt ");
    PrintInt(DtlsCidEigenLaenge(z) == 0 && DtlsCidPeerLaenge(z) == 8); PrintLn("");

    // ── Teil 2: zwei Nachrichten gleichzeitig ────────────────────────────
    var y: int64 := DtlsNeu(alloc(256));
    Print("plaetze "); PrintInt(DtlsHsPlaetze()); PrintLn("");

    var f: int64 := alloc(4096);
    // Nachricht seq 0: 60 Byte in zwei Haelften. Nachricht seq 1: 40 Byte
    // in zwei Haelften. Eingespeist wird VERSCHRAENKT, und die zweite
    // Nachricht wird ZUERST vollstaendig.
    var n: int64 := fragment(f, 1, 60, 0, 0, 30, 0x30);
    DtlsHsFragmentEinspeisen(y, f, n);
    Print("nach-1-plaetze "); PrintInt(DtlsHsPlaetzeAktiv(y)); PrintLn("");
    n := fragment(f, 2, 40, 1, 0, 20, 0x70);
    DtlsHsFragmentEinspeisen(y, f, n);
    Print("nach-2-plaetze "); PrintInt(DtlsHsPlaetzeAktiv(y)); PrintLn("");
    Print("keine-fertig "); PrintInt(DtlsHsFertig(y)); PrintLn("");
    // Die zweite Nachricht zuerst fertigstellen.
    n := fragment(f, 2, 40, 1, 20, 20, 0x70);
    DtlsHsFragmentEinspeisen(y, f, n);
    Print("eine-fertig "); PrintInt(DtlsHsFertig(y)); PrintLn("");
    // Fertig gemeldet wird trotzdem die KLEINERE message_seq, sobald sie da
    // ist. Vorher ist es seq 1, weil nur die vollstaendig ist.
    Print("fertig-ist-seq1 "); PrintInt(DtlsHsSeq(y)); PrintLn("");
    // Ein DOPPELTES Fragment zaehlt nicht als neue Byte.
    var d0: int64 := DtlsZaehlerDoppelt(y);
    n := fragment(f, 2, 40, 1, 20, 20, 0x70);
    DtlsHsFragmentEinspeisen(y, f, n);
    Print("doppelt-gezaehlt "); PrintInt(DtlsZaehlerDoppelt(y) - d0); PrintLn("");
    Print("doppelt-trotzdem-fertig "); PrintInt(DtlsHsFertig(y)); PrintLn("");
    // Jetzt die erste Nachricht vollenden: ab sofort ist SIE die naechste.
    n := fragment(f, 1, 60, 0, 30, 30, 0x30);
    DtlsHsFragmentEinspeisen(y, f, n);
    Print("fertig-ist-jetzt-seq0 "); PrintInt(DtlsHsSeq(y)); PrintLn("");
    Print("seq0-typ "); PrintInt(DtlsHsTyp(y)); Print(" len "); PrintInt(DtlsHsLen(y));
    Print(" inhalt "); PrintInt(rumpfStimmt(DtlsHsRumpf(y), 60, 0x30)); PrintLn("");
    DtlsHsVerbrauchen(y);
    // Nach dem Abnehmen von seq 0 kommt seq 1 heraus — unversehrt, obwohl
    // sie die ganze Zeit daneben lag.
    Print("danach-seq "); PrintInt(DtlsHsSeq(y)); Print(" len "); PrintInt(DtlsHsLen(y));
    Print(" inhalt "); PrintInt(rumpfStimmt(DtlsHsRumpf(y), 40, 0x70)); PrintLn("");
    DtlsHsVerbrauchen(y);
    Print("alles-abgenommen "); PrintInt(DtlsHsFertig(y));
    Print(" aktiv "); PrintInt(DtlsHsPlaetzeAktiv(y)); PrintLn("");

    // ── Teil 3: mehr Nachrichten als Plaetze ─────────────────────────────
    // Verworfen und GEZAEHLT, nicht still verdraengt: wer einen halben Flug
    // wegwirft, um Platz zu machen, verliert Daten ohne Spur.
    var w: int64 := DtlsNeu(alloc(256));
    var k: int64 := 0;
    while (k < DtlsHsPlaetze() + 2) {
        n := fragment(f, 1, 20, k, 0, 10, 0x10);
        DtlsHsFragmentEinspeisen(w, f, n);
        k := k + 1;
    }
    Print("voll-aktiv "); PrintInt(DtlsHsPlaetzeAktiv(w)); PrintLn("");
    Print("voll-gezaehlt "); PrintInt(DtlsZaehlerPlatzVoll(w)); PrintLn("");
    Print("voll-keine-fertig "); PrintInt(DtlsHsFertig(w)); PrintLn("");
    return 0;
}
LYXEOF

cat > "$TMP/soll.txt" <<'SOLLEOF'
cid-max 32
cid-zu-lang-abgelehnt 1
cid-null-mit-laenge-abgelehnt 1
ohne-cid-laenge 62
ohne-cid-c-bit 0
mit-cid-laenge-differenz 8
mit-cid-c-bit 1
mit-cid-bytes-im-kopf 1
mit-cid-gelesen 40 typ 23 verbraucht 1
mit-cid-inhalt-gleich 1
fremde-cid-abgewiesen 1
cid-ohne-vereinbarung-abgewiesen 1
cid-laengen-getrennt 1
plaetze 4
nach-1-plaetze 1
nach-2-plaetze 2
keine-fertig 0
eine-fertig 1
fertig-ist-seq1 1
doppelt-gezaehlt 20
doppelt-trotzdem-fertig 1
fertig-ist-jetzt-seq0 0
seq0-typ 1 len 60 inhalt 1
danach-seq 1 len 40 inhalt 1
alles-abgenommen 0 aktiv 0
voll-aktiv 4
voll-gezaehlt 2
voll-keine-fertig 0
SOLLEOF

pruefe_ziel() {   # ziel, emulator ("" = nativ)
  local ziel="$1" emu="${2:-}" flag=""
  [ "$ziel" != "x86_64" ] && flag="--target=$ziel"
  if [ "$ziel" != "x86_64" ] && [ -z "$emu" ]; then
    echo "    SKIP $ziel: kein Emulator im Pfad (tests/lib/qemu.sh)"
    return 0
  fi
  if ! ( cd "$ROOT" && timeout 900 "$LYXC" $flag --std-path="$ROOT" \
           "$TMP/cid.lyx" -o "$TMP/cid_$ziel" ) > "$TMP/log_$ziel" 2>&1; then
    no "$ziel uebersetzt" "$(grep -m1 -iE 'error|unbekannter Name' "$TMP/log_$ziel")"
    return 0
  fi
  if ! ( ulimit -v 8000000 -c 0; timeout 300 $emu "$TMP/cid_$ziel" \
           > "$TMP/ist_$ziel.txt" 2>&1 ); then
    no "$ziel laeuft" "$(tail -1 "$TMP/ist_$ziel.txt")"
    return 0
  fi
  if diff -q "$TMP/soll.txt" "$TMP/ist_$ziel.txt" > /dev/null 2>&1; then
    ok "$ziel: CID gelesen und geschrieben, zwei Nachrichten gleichzeitig (28 Zeilen deckungsgleich)"
  else
    no "$ziel: Abweichung" "$(diff "$TMP/soll.txt" "$TMP/ist_$ziel.txt" | head -8 | tr '\n' ' ')"
  fi
}

echo "--- #2693: DTLS Connection ID (RFC 9146) und Mehrfach-Reassemblierung ---"
pruefe_ziel x86_64
pruefe_ziel arm64   "$QEMU_ARM64"
pruefe_ziel riscv64 "$QEMU_RISCV64"

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ] || exit 1
