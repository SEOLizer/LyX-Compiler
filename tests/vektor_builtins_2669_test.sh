#!/bin/bash
# tests/vektor_builtins_2669_test.sh — #2669 Stufe 1: v_width, v_add_u8s, v_sub_u8s
#
# Zwei Pfade, EIN Ergebnis. Auf x86 emittiert codegen_x86 `paddusb`/`psubusb`;
# auf arm64, riscv, arm-cm und xtensa entfaltet ir_lower dieselbe Rechnung aus
# peek8/poke8 + ADD/SUB/AND/SAR, und lyxos (x86-Hardware, eigener Emitter)
# bekommt in emit_lyxos dieselben Bytes wie der ELF-Weg.
#
# Geprueft wird die WIRKUNG, nicht das Vorhandensein. Begruendung je Probe:
#
#  * Die SAETTIGUNG ist der ganze Punkt. Ein Test mit Mustern, die nie
#    ueberlaufen, waere auch von einer Umsetzung mit `paddb` erfuellt -- darum
#    stehen 255+255, 128+128 und 255+1 ausdruecklich in den Bahnen 0..2, und
#    eine eigene Probe belegt, dass sich diese Bahnen zwischen gesaettigter und
#    roher Rechnung UNTERSCHEIDEN. Ohne sie waere der Test blind fuer genau den
#    Fehler, den er finden soll (#1829-Klasse: im Wertebereich und trotzdem
#    falsch).
#  * Die Erwartung wird je Bahn GEGENGERECHNET (erwartetAdd/erwartetSub im
#    Programm), nicht gegen eine Tabelle gehalten.
#  * Eine unausgerichtete Basis wird in allen 15 Verschiebungen geprueft: der
#    Codegen laedt mit `movdqu`, und mit `movdqa` waere der Test bei
#    Verschiebung 1 nicht falsch, sondern tot (#2372).
#  * Es wird belegt, dass NUR 16 Byte geschrieben werden. Die Zielbytes 16..31
#    tragen vorher ein Muster; ohne diese Probe faellt ein Griff daneben erst
#    beim Aufrufer auf.
#  * lyxos laeuft hier nicht (dafuer braucht es den Kernel; der lokale
#    LBF-Lader faultet bei allozierendem Code unabhaengig von Defekten --
#    LyxOS liefert Syscall-Ergebnisse in rdx, Linux in rax). Darum wird dort am
#    ERZEUGNIS gemessen: die Bytefolgen muessen drinstehen, in der Form mit
#    [rax] statt [rdi], denn die Argumente kommen dort aus Slots.
set -u
cd "$(dirname "$0")/.."
. "$(dirname "$0")/lib/qemu.sh"
# Aufruf ueber $LYXC (tests/lyxc_umgebung_test.sh) und mit Ressourcengrenze
# (tests/lyxc_guard_coverage_test.sh) -- die beiden haengen zusammen: solange
# hier ./lyxc stuende, griffe der zweite Waechter gar nicht.
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/v.lyx" <<'EOF'
import std.io;
import std.alloc;

fn erwartetAdd(x: int64, y: int64): int64 {
  var s: int64 := x + y;
  if (s > 255) { return 255; }
  return s;
}
fn erwartetSub(x: int64, y: int64): int64 {
  var d: int64 := x - y;
  if (d < 0) { return 0; }
  return d;
}

fn main(): int64 {
  var fehler: int64 := 0;

  // 1: v_width meldet 16, nicht 1
  var w: int64 := v_width();
  if (w != 16) { Print("FAIL v_width\n"c); PrintIntLn(w); fehler := fehler + 1; }

  var a: int64 := alloc(64);
  var b: int64 := alloc(64);
  var z: int64 := alloc(64);

  // 2: Saettigung oben; Bahn 0..3 sind die Faelle, die eine rohe Addition verfehlt
  var i: int64 := 0;
  while (i < 16) {
    var va: int64 := 0; var vb: int64 := 0;
    if (i == 0) { va := 255; vb := 255; }
    if (i == 1) { va := 128; vb := 128; }
    if (i == 2) { va := 255; vb := 1;   }
    if (i == 3) { va := 127; vb := 128; }   // genau 255, klemmt NICHT
    if (i >= 4) { va := (i * 23 + 7) & 0xFF; vb := (i * 41 + 3) & 0xFF; }
    poke8(a + i, va); poke8(b + i, vb);
    poke8(z + i, 0xAA);
    i := i + 1;
  }
  v_add_u8s(a, b, z);
  i := 0;
  while (i < 16) {
    var soll: int64 := erwartetAdd(peek8(a + i), peek8(b + i));
    if (peek8(z + i) != soll) {
      Print("FAIL add Bahn\n"c); PrintIntLn(i);
      Print("ist\n"c); PrintIntLn(peek8(z + i));
      Print("soll\n"c); PrintIntLn(soll);
      fehler := fehler + 1;
    }
    i := i + 1;
  }

  // 3: Saettigung unten
  i := 0;
  while (i < 16) {
    var va: int64 := 0; var vb: int64 := 0;
    if (i == 0) { va := 0;   vb := 255; }
    if (i == 1) { va := 10;  vb := 11;  }
    if (i == 2) { va := 255; vb := 0;   }
    if (i == 3) { va := 128; vb := 128; }
    if (i >= 4) { va := (i * 13 + 5) & 0xFF; vb := (i * 37 + 9) & 0xFF; }
    poke8(a + i, va); poke8(b + i, vb);
    poke8(z + i, 0xAA);
    i := i + 1;
  }
  v_sub_u8s(a, b, z);
  i := 0;
  while (i < 16) {
    var soll: int64 := erwartetSub(peek8(a + i), peek8(b + i));
    if (peek8(z + i) != soll) {
      Print("FAIL sub Bahn\n"c); PrintIntLn(i);
      Print("ist\n"c); PrintIntLn(peek8(z + i));
      Print("soll\n"c); PrintIntLn(soll);
      fehler := fehler + 1;
    }
    i := i + 1;
  }

  // 4: nur 16 Byte angefasst
  var k: int64 := 16;
  while (k < 32) { poke8(z + k, 0x5A); k := k + 1; }
  v_add_u8s(a, b, z);
  k := 16;
  while (k < 32) {
    if (peek8(z + k) != 0x5A) {
      Print("FAIL ueber 16 Byte hinaus geschrieben\n"c); PrintIntLn(k);
      fehler := fehler + 1;
    }
    k := k + 1;
  }

  // 5: unausgerichtete Basis, alle 15 Verschiebungen
  var gross: int64 := alloc(128);
  var v: int64 := 1;
  while (v < 16) {
    var q: int64 := 0;
    while (q < 16) {
      poke8(gross + v + q, (q * 29 + 11) & 0xFF);
      poke8(b + q, (q * 17 + 200) & 0xFF);
      q := q + 1;
    }
    v_add_u8s(gross + v, b, z);
    q := 0;
    while (q < 16) {
      var soll: int64 := erwartetAdd(peek8(gross + v + q), peek8(b + q));
      if (peek8(z + q) != soll) {
        Print("FAIL unausgerichtet, Verschiebung\n"c); PrintIntLn(v);
        fehler := fehler + 1;
      }
      q := q + 1;
    }
    v := v + 1;
  }

  // 6: die Muster UNTERSCHEIDEN Saettigung von roher Addition
  var i6: int64 := 0;
  while (i6 < 16) {
    var va: int64 := 0; var vb: int64 := 0;
    if (i6 == 0) { va := 255; vb := 255; }
    if (i6 == 1) { va := 128; vb := 128; }
    if (i6 == 2) { va := 255; vb := 1;   }
    if (i6 >= 3) { va := 1; vb := 1; }
    poke8(a + i6, va); poke8(b + i6, vb);
    i6 := i6 + 1;
  }
  v_add_u8s(a, b, z);
  var unterschieden: int64 := 0;
  i6 := 0;
  while (i6 < 3) {
    var roh: int64 := (peek8(a + i6) + peek8(b + i6)) & 0xFF;
    if (peek8(z + i6) != roh) { unterschieden := unterschieden + 1; }
    i6 := i6 + 1;
  }
  if (unterschieden != 3) {
    Print("FAIL Muster unterscheidet Saettigung nicht\n"c);
    PrintIntLn(unterschieden);
    fehler := fehler + 1;
  }

  if (fehler == 0) { Print("ALL PASS\n"c); }
  Print("FEHLER\n"c); PrintIntLn(fehler);
  return 0;
}
EOF

# --- x86: der SSE-Pfad ------------------------------------------------------
if "$LYXC" --std-path=. "$T/v.lyx" -o "$T/v_x86" > "$T/c.x86" 2>&1; then
  AUS="$("$T/v_x86" 2>&1)"
  case "$AUS" in
    *"ALL PASS"*) ok "x86: alle sechs Proben (SSE-Pfad)" ;;
    *) nok "x86: Proben nicht bestanden" "$(echo "$AUS" | tr '\n' ' ' | cut -c1-200)" ;;
  esac
else
  nok "x86: uebersetzt nicht" "$(tail -2 "$T/c.x86" | tr '\n' ' ')"
fi

# --- IR-Ziele: die Entfaltung ------------------------------------------------
# arm64 und riscv gehen denselben IR-Weg wie arm-cm und xtensa; wo die zwei
# bitgleich sind, ist die Entfaltung belegt (dreimal war ein gemeldeter
# "lyxos-Bug" in Wahrheit der gemeinsame IR-Weg: #1786, #1787, #1798).
for Z in arm64 riscv; do
  EMU="$QEMU_ARM64"; [ "$Z" = riscv ] && EMU="$QEMU_RISCV64"
  if [ -z "$EMU" ] || ! command -v ${EMU%% *} > /dev/null 2>&1; then
    echo "SKIP $Z: kein Emulator"
    continue
  fi
  if "$LYXC" --std-path=. --target=$Z "$T/v.lyx" -o "$T/v_$Z" > "$T/c.$Z" 2>&1; then
    AUS="$(cd "$T" && timeout 300 $EMU "./v_$Z" 2>&1)"
    rm -f "$T"/qemu_*.core
    case "$AUS" in
      *"ALL PASS"*) ok "$Z: alle sechs Proben (skalare Entfaltung)" ;;
      *) nok "$Z: Proben nicht bestanden" "$(echo "$AUS" | tr '\n' ' ' | cut -c1-200)" ;;
    esac
  else
    nok "$Z: uebersetzt nicht" "$(tail -2 "$T/c.$Z" | tr '\n' ' ')"
  fi
done

# --- lyxos: am Erzeugnis -----------------------------------------------------
if "$LYXC" --std-path=. --target=lyxos "$T/v.lyx" -o "$T/v_lyxos" > "$T/c.lyxos" 2>&1; then
  HEX="$(xxd -p "$T/v_lyxos" | tr -d '\n')"
  N_ADD=$(echo "$HEX" | grep -o "660fdcc1" | wc -l)   # paddusb xmm0, xmm1
  N_SUB=$(echo "$HEX" | grep -o "660fd8c1" | wc -l)   # psubusb xmm0, xmm1
  N_LD=$(echo "$HEX"  | grep -o "f30f6f00" | wc -l)   # movdqu xmm0, [rax]
  if [ "$N_ADD" -ge 1 ] && [ "$N_SUB" -ge 1 ]; then
    ok "lyxos: paddusb ($N_ADD x) und psubusb ($N_SUB x) im Abbild"
  else
    nok "lyxos: Vektorbefehle fehlen im Abbild" "paddusb=$N_ADD psubusb=$N_SUB"
  fi
  # Die Slot-Form belegt, dass der lyxos-Zweig genommen wurde und nicht
  # versehentlich der ELF-Zweig: dort stuende [rdi] (f30f6f07).
  if [ "$N_LD" -ge 1 ]; then
    ok "lyxos: Argumente aus Slots geladen (movdqu xmm0,[rax], $N_LD x)"
  else
    nok "lyxos: keine Slot-Form -- falscher Zweig?" "f30f6f00 nicht gefunden"
  fi
else
  nok "lyxos: uebersetzt nicht" "$(tail -3 "$T/c.lyxos" | tr '\n' ' ')"
fi

# --- die Entfaltung darf NICHT auf x86 landen --------------------------------
# Gegenrichtung: waere die Bedingung in ir_lower zu weit gefasst, bekaeme x86
# die skalare Fassung und der Test oben bliebe trotzdem gruen -- nur langsam.
# Darum wird am x86-Erzeugnis belegt, dass der Befehl wirklich drinsteht.
HEXX="$(xxd -p "$T/v_x86" 2>/dev/null | tr -d '\n')"
if echo "$HEXX" | grep -q "660fdcc1" && echo "$HEXX" | grep -q "f30f6f07"; then
  ok "x86: paddusb und movdqu xmm0,[rdi] im Erzeugnis (kein stiller Rueckfall)"
else
  nok "x86: Vektorbefehl fehlt -- stiller Rueckfall auf die Entfaltung?"
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
