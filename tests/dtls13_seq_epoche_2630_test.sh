#!/usr/bin/env bash
# tests/dtls13_seq_epoche_2630_test.sh — #2630: die Sequenznummern des
# Record-Schreibers zaehlen JE EPOCHE (RFC 9147 §4.2.2).
#
# ── Warum dieser Test existiert ───────────────────────────────────────────
# #2630 Punkt 2 nennt als letzte Zeile „**eine** Sequenznummernfolge fuer
# alle Epochen" und bezeichnet sie als den einzigen der benannten Punkte,
# der eine echte Gegenstelle stoeren KANN. Nachgemessen mit lyxc 1.2.51C
# trifft das nicht zu: `DtlsSchluesselSetzen` setzt den Schreibzaehler bei
# jeder neuen Epoche auf 0, und die Wiederholung gibt die GEMERKTEN BYTES
# unveraendert heraus, zieht also gar keine neue Nummer.
#
# Damit ist die Eigenschaft da — und genau deshalb gehoert sie in einen
# Test. Sie steckt in zwei Zeilen (`poke64(z + D_W_SEQ, 0)` und dem
# `richtung`-Zweig darum), und beide sind leicht zu verlieren: wer den
# Zaehler einmal aus dem Epochenzweig heraushebt, bekommt genau den Fehler,
# den das Issue beschreibt, und er fiele erst an einer fremden Gegenstelle
# auf.
#
# ── Beide Seiten, und die zweite ist die wichtige ─────────────────────────
# Dass die Nummern nach einem Epochenwechsel bei 0 anfangen, wuerde auch
# eine Umsetzung erfuellen, die den Zaehler bei JEDEM Schluesselsetzen
# nullt — auch beim LESESCHLUESSEL. Die waere falsch: Lese- und
# Schreibrichtung haben getrennte Epochen und getrennte Zaehler, und ein
# Reset durch die Leserichtung wuerde mitten im Schreibfluss Nummern
# wiederholen. Prueffall 4 schliesst das aus.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }

cat > "$TMP/seq.lyx" <<'LYXEOF'
unit main;
import std.io;
import std.alloc;
import std.net.dtls13;

// Der Klartextkopf (§4.1): Typ(1) Version(2) Epoche(2) Sequenz(6) Laenge(2).
// Im verschluesselten Kopf steht die Nummer MASKIERT (§4.2.3) und ist von
// aussen nicht lesbar — darum wird dort der Zaehler selbst gelesen.
fn seqKlartext(b: int64): int64 {
    var s: int64 := 0;
    var i: int64 := 0;
    while (i < 6) { s := s * 256 + peek8(b + 5 + i); i := i + 1; }
    return s;
}
fn epocheKlartext(b: int64): int64 { return peek8(b + 3) * 256 + peek8(b + 4); }

// D_W_SEQ, der Schreibzaehler. Der Offset ist unitintern; er steht hier,
// weil die verschluesselte Nummer maskiert ist und kein oeffentlicher Leser
// existiert. Wandert das Feld, meldet dieser Test es laut — das ist der
// gewollte Preis und besser als eine Messung, die nichts sieht.
con W_SEQ: int64 := 376;

fn geheimnisBauen(p: int64): void {
    var i: int64 := 0;
    while (i < 32) { poke8(p + i, i); i := i + 1; }
}

fn main(): int64 {
    var cfg: int64 := alloc(256);
    var z: int64 := DtlsNeu(cfg);
    if (z == 0) { PrintLn("KEIN-ZUSTAND"); return 1; }
    var daten: int64 := alloc(16);
    var i: int64 := 0;
    while (i < 8) { poke8(daten + i, 65 + i); i := i + 1; }
    var out: int64 := alloc(4096);
    var secret: int64 := alloc(48);
    geheimnisBauen(secret);

    // 1: Epoche 0, Klartext — die Nummern laufen von 0 hoch.
    var k: int64 := 0;
    while (k < 3) {
        DtlsRecordSchreiben(z, 22, daten, 8, out, 4096);
        Print("e0-record "); PrintInt(k);
        Print(" epoche "); PrintInt(epocheKlartext(out));
        Print(" seq "); PrintInt(seqKlartext(out)); PrintLn("");
        k := k + 1;
    }
    Print("e0-zaehler-danach "); PrintInt(peek64(z + W_SEQ)); PrintLn("");

    // 2: Schreibschluessel der Epoche 2 — der Zaehler faengt neu an.
    DtlsSchluesselSetzen(z, 1, 2, secret, 32, 16, 1);
    Print("e2-zaehler-nach-schluessel "); PrintInt(peek64(z + W_SEQ)); PrintLn("");

    // 3: zwei Records in Epoche 2 — Epochenbits und Zaehler.
    k := 0;
    while (k < 2) {
        DtlsRecordSchreiben(z, 23, daten, 8, out, 4096);
        Print("e2-record "); PrintInt(k);
        Print(" epochebits "); PrintInt(peek8(out) & 3);
        Print(" zaehler "); PrintInt(peek64(z + W_SEQ)); PrintLn("");
        k := k + 1;
    }

    // 4: Der LESESCHLUESSEL darf den Schreibzaehler NICHT anfassen.
    DtlsSchluesselSetzen(z, 2, 3, secret, 32, 16, 1);
    Print("zaehler-nach-leseschluessel "); PrintInt(peek64(z + W_SEQ)); PrintLn("");

    // 5: Die Wiederholung gibt die gemerkten Bytes heraus und zieht keine
    //    neue Nummer — sonst saehe die Gegenseite fuer dieselbe Nachricht
    //    zwei verschiedene Nummern.
    var flug: int64 := alloc(64);
    var fj: int64 := 0;
    while (fj < 32) { poke8(flug + fj, 200 + (fj % 16)); fj := fj + 1; }
    DtlsFlugMerken(z, flug, 32, 1000);
    var vorher: int64 := peek64(z + W_SEQ);
    var w1: int64 := DtlsFlugWiederholen(z, 9000, out, 4096);
    var gleich: int64 := 1;
    var wj: int64 := 0;
    while (wj < 32) {
        if (peek8(out + wj) != peek8(flug + wj)) { gleich := 0; }
        wj := wj + 1;
    }
    Print("wiederholung-laenge "); PrintInt(w1); PrintLn("");
    Print("wiederholung-bytegleich "); PrintInt(gleich); PrintLn("");
    Print("wiederholung-zaehler-unberuehrt ");
    if (peek64(z + W_SEQ) == vorher) { PrintInt(1); } else { PrintInt(0); }
    PrintLn("");
    return 0;
}
LYXEOF

cat > "$TMP/soll.txt" <<'SOLLEOF'
e0-record 0 epoche 0 seq 0
e0-record 1 epoche 0 seq 1
e0-record 2 epoche 0 seq 2
e0-zaehler-danach 3
e2-zaehler-nach-schluessel 0
e2-record 0 epochebits 2 zaehler 1
e2-record 1 epochebits 2 zaehler 2
zaehler-nach-leseschluessel 2
wiederholung-laenge 32
wiederholung-bytegleich 1
wiederholung-zaehler-unberuehrt 1
SOLLEOF

pruefe_ziel() {   # ziel, emulator ("" = nativ)
  local ziel="$1" emu="${2:-}" flag=""
  [ "$ziel" != "x86_64" ] && flag="--target=$ziel"
  if [ "$ziel" != "x86_64" ] && [ -z "$emu" ]; then
    echo "    SKIP $ziel: kein Emulator im Pfad (tests/lib/qemu.sh)"
    return 0
  fi
  if ! ( cd "$ROOT" && timeout 900 "$LYXC" $flag --std-path="$ROOT" \
           "$TMP/seq.lyx" -o "$TMP/seq_$ziel" ) > "$TMP/log_$ziel" 2>&1; then
    no "$ziel uebersetzt" "$(grep -m1 -iE 'error|unbekannter Name' "$TMP/log_$ziel")"
    return 0
  fi
  if ! ( ulimit -v 8000000 -c 0; timeout 300 $emu "$TMP/seq_$ziel" \
           > "$TMP/ist_$ziel.txt" 2>&1 ); then
    no "$ziel laeuft" "$(tail -1 "$TMP/ist_$ziel.txt")"
    return 0
  fi
  if diff -q "$TMP/soll.txt" "$TMP/ist_$ziel.txt" > /dev/null 2>&1; then
    ok "$ziel: Sequenznummern zaehlen je Epoche (11 Zeilen deckungsgleich)"
  else
    no "$ziel: Abweichung" "$(diff "$TMP/soll.txt" "$TMP/ist_$ziel.txt" | head -6 | tr '\n' ' ')"
  fi
}

echo "--- #2630: DTLS-Sequenznummern je Epoche (RFC 9147 §4.2.2) ---"
pruefe_ziel x86_64
pruefe_ziel arm64   "$QEMU_ARM64"
pruefe_ziel riscv64 "$QEMU_RISCV64"

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
