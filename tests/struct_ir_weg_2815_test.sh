#!/bin/bash
# tests/struct_ir_weg_2815_test.sh — #2815: `struct`-Variablen auf dem IR-Weg
#
# Vor dieser Aenderung brach JEDE Variable eines mit `struct` deklarierten Typs
# die Uebersetzung auf arm64, riscv und windows-arm64 ab ("Feld nicht
# aufloesbar"), waehrend x86 dasselbe Programm richtig rechnete. Ursache war
# eine Aufzaehlung mit fehlender Herkunft: die Typdeklarationstabelle in
# src/ir_lower.lyx kannte nur NK_TYPE_DECL, nicht NK_STRUCT_DECL.
#
# Geprueft wird der WERT, nicht die Uebersetzbarkeit: bei um 8 verschobenen
# Versaetzen wuerde ein Uebersetzbarkeitstest gruen bleiben. Jede Erwartung ist
# gegen den x86-Lauf desselben Programms gestellt — x86 ist hier die
# funktionierende Seite, nicht die Vermutung.
set -u
cd "$(dirname "$0")/.."
. "$(dirname "$0")/lib/qemu.sh"
# Der Aufruf geht ueber $LYXC, nicht ueber ./lyxc: tests/lyxc_umgebung_test.sh
# wacht darueber, damit ein Lauf gegen einen anderen Compiler (Paketbau,
# Vergleich gegen einen Vorstand) nicht still den Baum-Compiler nimmt. Sonst
# meldet die Suite gruen und hat etwas anderes gemessen, als draufsteht.
LYXC=${LYXC:-./lyxc}
# Und damit kommt die zweite Pflicht: tests/lyxc_guard_coverage_test.sh
# verlangt von jeder Suite, die $LYXC ruft, die Ressourcengrenze. Der Grund ist
# nicht Formsache -- ein Compilerlauf ohne Deckel trifft bei einer Endlosschleife
# nicht nur sich selbst, der OOM-Killer sucht sich den groessten Verbraucher im
# System. Die zwei Waechter haengen zusammen: solange hier ./lyxc stand, griff
# der zweite gar nicht.
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()   { echo "PASS $1"; PASS=$((PASS+1)); }
nok()  { echo "FAIL $1"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# --- Programm 1: Feldzugriff, Versaetze, gepackt und ungepackt --------------
cat > "$T/p1.lyx" <<'EOF'
unit p1;
import std.alloc;
struct Weit { a: uint8; b: uint8; }
@packed
struct Dicht { a: uint8; b: uint8; c: uint16; d: uint32; }
fn main(): int64 {
  var s: Weit;  s.a := 0x55; s.b := 0x77;
  PrintInt(s.a as int64); PrintStr(" "c); PrintInt(s.b as int64); PrintLn("");
  var p: int64 := alloc(32);
  var i: int64 := 0;
  while (i < 32) { poke8(p + i, 0); i := i + 1; }
  var d: Dicht := p as Dicht;
  d.a := 0xAB; d.b := 0x02; d.c := 0x0102; d.d := 0xDEAD;
  PrintInt(peek8(p + 0) as int64); PrintStr(" "c);
  PrintInt(peek8(p + 1) as int64); PrintStr(" "c);
  PrintInt(peek16(p + 2) as int64); PrintStr(" "c);
  PrintInt(peek32(p + 4) as int64); PrintLn("");
  var w: int64 := alloc(32);
  var j: int64 := 0;
  while (j < 32) { poke8(w + j, 0); j := j + 1; }
  var u: Weit := w as Weit;
  u.a := 0x11; u.b := 0x22;
  PrintInt(peek8(w + 0) as int64); PrintStr(" "c);
  PrintInt(peek8(w + 8) as int64); PrintLn("");
  return 0;
}
EOF

"$LYXC" --std-path=. "$T/p1.lyx" -o "$T/p1_x86" > /dev/null 2>&1
if [ ! -x "$T/p1_x86" ]; then nok "x86 uebersetzt das Pruefprogramm"; else
  ERW="$("$T/p1_x86" 2>&1)"
  ok "x86 uebersetzt und laeuft"
  # Die Erwartung steht fest im Test, nicht nur im x86-Lauf: sonst wuerde ein
  # gemeinsamer Fehler beider Seiten unbemerkt durchgehen.
  SOLL="85 119
171 2 258 57005
17 34"
  if [ "$ERW" = "$SOLL" ]; then ok "x86-Werte sind die erwarteten"
  else nok "x86-Werte unerwartet: $(echo "$ERW" | tr '\n' '|')"; fi

  for Z in arm64 riscv; do
    Q=$QEMU_ARM64; [ "$Z" = riscv ] && Q=$QEMU_RISCV64
    if [ -z "$Q" ]; then echo "SKIP $Z (kein qemu)"; continue; fi
    "$LYXC" --std-path=. --target=$Z "$T/p1.lyx" -o "$T/p1_$Z" > /dev/null 2>&1
    if [ ! -s "$T/p1_$Z" ]; then nok "$Z uebersetzt struct-Variablen"; continue; fi
    ok "$Z uebersetzt struct-Variablen"
    IST="$($Q "$T/p1_$Z" 2>&1)"
    if [ "$IST" = "$ERW" ]; then ok "$Z liefert dieselben Werte wie x86"
    else nok "$Z weicht ab: $(echo "$IST" | tr '\n' '|')"; fi
  done
fi

# --- Programm 2: @big_endian dreht die Bytes, auf JEDEM Ziel gleich ------
# Frueher Stand dieses Tests verlangte hier eine ABLEHNUNG (#2815 nannte den
# Bytetausch als eigenes Vorhaben). Dann wurde die Luecke geschlossen, und der
# Test waere rot geworden, obwohl die Sache besser wurde -- die Arbeitsregeln
# nennen genau das: ein Test darf nicht voraussetzen, dass eine Luecke offen
# bleibt. Jetzt wird die WIRKUNG geprueft, und die bleibt richtig, egal wie
# der Tausch erzeugt wird.
#
# Geprueft wird in beide Richtungen: die rohen Bytes im Speicher (Ordnung) UND
# der Ruecklauf durch das Feld (schreiben, lesen, Ausgangswert). Nur die rohen
# Bytes sehen die Ordnung; nur der Ruecklauf sieht, dass Lese- und Schreibseite
# zueinander passen. Ein doppelt gedrehter Wert waere im Ruecklauf richtig und
# im Speicher falsch.
cat > "$T/p2.lyx" <<'EOF'
unit p2;
import std.alloc;
@packed
struct Kopf {
  @big_endian laenge:   uint16;
  @big_endian kennung:  uint32;
}
fn main(): int64 {
  var p: int64 := alloc(32);
  var i: int64 := 0;
  while (i < 32) { poke8(p + i, 0); i := i + 1; }
  var k: Kopf := p as Kopf;
  k.laenge  := 0x1234;
  k.kennung := 0xDEADBEEF;
  PrintInt(peek8(p + 0) as int64); PrintStr(" "c); PrintInt(peek8(p + 1) as int64); PrintStr(" | "c);
  PrintInt(peek8(p + 2) as int64); PrintStr(" "c); PrintInt(peek8(p + 3) as int64); PrintStr(" "c);
  PrintInt(peek8(p + 4) as int64); PrintStr(" "c); PrintInt(peek8(p + 5) as int64); PrintStr(" | "c);
  PrintInt(k.laenge as int64); PrintStr(" "c); PrintInt(k.kennung as int64); PrintLn("");
  return 0;
}
EOF
# 0x1234 big-endian = 18 52; 0xDEADBEEF = 222 173 190 239; Ruecklauf 4660 / 3735928559
BE_SOLL="18 52 | 222 173 190 239 | 4660 3735928559"
if "$LYXC" --std-path=. "$T/p2.lyx" -o "$T/p2_x86" > /dev/null 2>&1; then
  BE_X86="$("$T/p2_x86" 2>&1)"
  if [ "$BE_X86" = "$BE_SOLL" ]; then ok "x86: @big_endian-Bytes und Ruecklauf"
  else nok "x86 weicht ab: $BE_X86"; fi
else
  nok "x86 uebersetzt @big_endian nicht"
  BE_X86=""
fi
for Z in arm64 riscv; do
  Q=$QEMU_ARM64; [ "$Z" = riscv ] && Q=$QEMU_RISCV64
  if [ -z "$Q" ]; then echo "SKIP $Z (kein qemu)"; continue; fi
  if ! "$LYXC" --std-path=. --target=$Z "$T/p2.lyx" -o "$T/p2_$Z" > /dev/null 2>&1; then
    nok "$Z uebersetzt @big_endian"; continue
  fi
  IST="$($Q "$T/p2_$Z" 2>&1)"
  if [ "$IST" = "$BE_SOLL" ]; then ok "$Z: @big_endian-Bytes und Ruecklauf wie x86"
  else nok "$Z weicht ab: $IST"; fi
done
# Die Suite im Baum, die es als Ganzes prueft (Rundlauf, Breiten, Mischstruct).
for Z in arm64 riscv; do
  Q=$QEMU_ARM64; [ "$Z" = riscv ] && Q=$QEMU_RISCV64
  if [ -z "$Q" ]; then continue; fi
  if "$LYXC" --std-path=. --target=$Z tests/big_endian_test.lyx -o "$T/bg_$Z" > /dev/null 2>&1 \
     && [ "$($Q "$T/bg_$Z" 2>&1 | tail -1)" = "ALL PASSED" ]; then
    ok "$Z: tests/big_endian_test.lyx ALL PASSED"
  else
    nok "$Z: tests/big_endian_test.lyx nicht gruen"
  fi
done

# --- Programm 3: windows-arm64 geht denselben IR-Weg -----------------------
# Kein Laeufer vorhanden, darum am Erzeugnis: es entsteht ueberhaupt eines,
# und es ist ein PE fuer AArch64 (Machine 0xAA64 an Offset e_lfanew+4).
if "$LYXC" --std-path=. --target=windows-arm64 "$T/p1.lyx" -o "$T/p1_win" > /dev/null 2>&1 && [ -s "$T/p1_win" ]; then
  MACH=$(python3 - "$T/p1_win" <<'PY'
import sys,struct
d=open(sys.argv[1],'rb').read()
e=struct.unpack_from('<I',d,0x3c)[0]
print(hex(struct.unpack_from('<H',d,e+4)[0]))
PY
)
  if [ "$MACH" = "0xaa64" ]; then ok "windows-arm64 erzeugt ein AArch64-PE mit struct-Variablen"
  else nok "windows-arm64: Machine $MACH statt 0xaa64"; fi
else
  nok "windows-arm64 uebersetzt struct-Variablen nicht"
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ] || exit 1
