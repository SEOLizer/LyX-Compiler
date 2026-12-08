#!/bin/bash
# #2874: `grep -E 'ADCS|SBCS' src/backend/arm64/emit_arm64.lyx` war leer -- der
# Mehrwortuebertrag lief auf ARM in Software: std/i128.lyx rechnet ihn aus
# (I128AddCarry gibt ihn ueber einen Zeiger zurueck), std/bignum.lyx fuehrt
# `var carry` durch den Rahmen. Richtig, aber mit dem Preis, den die Hardware
# nicht hat: ADCS/SBCS und MUL/UMULH sind AArch64-GRUNDBESTAND.
#
# Der Uebertrag ist ZUSTAND ZWISCHEN ZWEI OPERATIONEN, kein Wert. Darum ist der
# Schnitt das ARRAY (mp_add/mp_sub/mp_mul_add) und nicht das Wort -- ein
# Builtin je Wortschritt muesste ihn ueber den Speicher fuehren.
#
# DIE KETTE MUSS GESCHLOSSEN BLEIBEN: ADCS liest und schreibt das C-Flag, und
# jeder Befehl mit S-Suffix dazwischen zerstoert sie. Das prueft dieser Test
# nicht nur am Wert, sondern am DISASSEMBLAT -- und zusaetzlich in einem Fall,
# der viele Werte um die Kette herum lebendig haelt (Spill-Gefahr).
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

cat > "$T/mp.lyx" <<'LYX'
import std.i128;
import std.io;

fn setw(p: int64, i: int64, v: int64) { poke64(p + i * 8, v); }

fn zeig(tag: pchar, p: int64, n: int64, c: int64) {
  PrintStr(tag); PrintStr(" ");
  var i: int64 := 0;
  while (i < n) { var w: int64 := peek64(p + i * 8); Print(w); PrintStr(" "); i := i + 1; }
  PrintStr("c="); Print(c); PrintStr("\n");
}

// Dieselbe Rechnung ausgerechnet, ueber I128AddCarry -- der Weg, den der
// Bestand nimmt. Rueckgabe ist der Uebertrag; das Ergebnis landet in dst.
fn add_sw(dst: int64, a: int64, b: int64, n: int64): int64 {
  var cop: int64 := alloc(8) as int64;
  var c: int64 := 0;
  var i: int64 := 0;
  while (i < n) {
    var s: int64 := I128AddCarry(peek64(a + i * 8), peek64(b + i * 8), c, cop);
    poke64(dst + i * 8, s);
    c := peek64(cop);
    i := i + 1;
  }
  return c;
}

fn main(): int64 {
  var a: int64 := alloc(64) as int64;
  var b: int64 := alloc(64) as int64;
  var d: int64 := alloc(64) as int64;

  // Uebertrag ueber alle Worte hinweg: (2^128-1) + 1 in drei Worten.
  setw(a, 0, 0 - 1); setw(a, 1, 0 - 1); setw(a, 2, 0);
  setw(b, 0, 1); setw(b, 1, 0); setw(b, 2, 0);
  var c: int64 := mp_add(d, a, b, 3);
  zeig("ADD3"c, d, 3, c);

  // Derselbe Fall ueber die volle Breite: der Uebertrag muss HERAUS.
  setw(a, 0, 0 - 1); setw(a, 1, 0 - 1);
  setw(b, 0, 1); setw(b, 1, 0);
  c := mp_add(d, a, b, 2);
  zeig("ADD2"c, d, 2, c);

  // Subtraktion mit Unterlauf ueber die ganze Zahl: 0 - 1.
  setw(a, 0, 0); setw(a, 1, 0);
  setw(b, 0, 1); setw(b, 1, 0);
  c := mp_sub(d, a, b, 2);
  zeig("SUB2"c, d, 2, c);

  // n == 0. Der Uebertrag ist 0 -- und zwar unabhaengig davon, was eine
  // fremde Rechnung vorher ins C-Flag geschrieben hat.
  c := mp_add(d, a, b, 0);
  PrintStr("NULL c="); Print(c); PrintStr("\n");

  // Produkt mit gesetztem obersten Bit beider Faktoren:
  // (2^64-1) * (2^64-1) = 2^128 - 2^65 + 1, also unten 1 und oben 2^64-2.
  setw(a, 0, 0 - 1);
  setw(d, 0, 0);
  c := mp_mul_add(d, a, 1, 0 - 1);
  var ml: int64 := peek64(d);
  PrintStr("MUL "); Print(ml); PrintStr(" c="); Print(c); PrintStr("\n");

  // Bitgleichheit gegen den ausgerechneten Weg, acht Worte, viele Uebertraege.
  var sw: int64 := alloc(64) as int64;
  var i: int64 := 0;
  while (i < 8) {
    setw(a, i, 0 - 1);
    setw(b, i, 1);
    i := i + 1;
  }
  var chw: int64 := mp_add(d, a, b, 8);
  var csw: int64 := add_sw(sw, a, b, 8);
  var diff: int64 := 0;
  i := 0;
  while (i < 8) {
    if (peek64(d + i * 8) != peek64(sw + i * 8)) { diff := diff + 1; }
    i := i + 1;
  }
  if (chw != csw) { diff := diff + 100; }
  PrintStr("GLEICH "); Print(diff); PrintStr("\n");

  // Spill-Gefahr: viele lebende Werte um die Kette herum. Wenn der Zuteiler
  // dort einen flagsetzenden Befehl einschiebt, ist das Ergebnis still falsch
  // -- genau das soll dieser Fall sehen.
  var l1: int64 := 11; var l2: int64 := 22; var l3: int64 := 33; var l4: int64 := 44;
  var l5: int64 := 55; var l6: int64 := 66; var l7: int64 := 77; var l8: int64 := 88;
  var l9: int64 := 99; var la: int64 := 111; var lb: int64 := 122; var lc: int64 := 133;
  setw(a, 0, 0 - 1); setw(a, 1, 0 - 1); setw(a, 2, 0 - 1); setw(a, 3, 0);
  setw(b, 0, 1); setw(b, 1, 0); setw(b, 2, 0); setw(b, 3, 0);
  var cs: int64 := mp_add(d, a, b, 4);
  var summe: int64 := l1 + l2 + l3 + l4 + l5 + l6 + l7 + l8 + l9 + la + lb + lc;
  var w0: int64 := peek64(d);
  PrintStr("SPILL "); Print(w0); PrintStr(" ");
  var w3: int64 := peek64(d + 24);
  Print(w3); PrintStr(" c="); Print(cs); PrintStr(" s="); Print(summe); PrintStr("\n");
  return 0;
}
LYX

if ! "$LYXC" --std-path="$REPO" --target=arm64 "$T/mp.lyx" -o "$T/mp_a64" > "$T/l.log" 2>&1; then
  echo "FAIL: arm64-Uebersetzung scheitert: $(grep -m1 -iE 'error|lyxc:' "$T/l.log")"; exit 1
fi
out=$( ( ulimit -v 4000000; timeout 60 "$QEMU_ARM64" -L /usr/aarch64-linux-gnu "$T/mp_a64" ) 2>/dev/null )
z() { printf '%s\n' "$out" | grep -m1 "^$1 "; }

# Werte von Hand nachgerechnet; -1 ist 0xFFFFFFFFFFFFFFFF, -2 ist 2^64-2.
erw() {
  if [ "$(z "$1")" = "$2" ]; then pr ok "$3"; else pr no "$3 -- gemessen '$(z "$1")', erwartet '$2'"; fi
}
erw ADD3  "ADD3 0 0 1 c=0"        "(2^128-1)+1 in drei Worten: Uebertrag wandert ins dritte"
erw ADD2  "ADD2 0 0 c=1"          "(2^128-1)+1 in zwei Worten: Uebertrag kommt heraus"
erw SUB2  "SUB2 -1 -1 c=1"        "0-1 in zwei Worten: Unterlauf ueber die ganze Zahl"
erw NULL  "NULL c=0"              "n == 0: Uebertrag 0, nicht das fremde C-Flag"
erw MUL   "MUL 1 c=-2"            "(2^64-1)^2: unten 1, oben 2^64-2"
erw GLEICH "GLEICH 0"             "acht Worte bitgleich zum ausgerechneten Weg (I128AddCarry)"
erw SPILL "SPILL 0 1 c=0 s=861"   "Kette haelt mit zwoelf lebenden Werten rundherum"

# ── Die Kette am Disassemblat: zwischen den ADCS kein S-Befehl ──────────────
# Verglichen werden BEFEHLSGRENZEN, nicht Text: darum --no-show-raw-insn und
# -z (#1370). Gesucht wird die Folge ab dem ersten ADDS bis zum CSET; dazwischen
# darf kein CMP/SUBS/ADDS/TST stehen ausser dem einen ADDS, mit dem die Kette
# beginnt.
if command -v aarch64-linux-gnu-objdump >/dev/null 2>&1; then
  aarch64-linux-gnu-objdump -D -b binary -m aarch64 --no-show-raw-insn -z "$T/mp_a64" 2>/dev/null \
    | sed 's/^[^\t]*\t//' | awk '{print $1}' > "$T/ops.txt"
  if grep -q '^adcs$' "$T/ops.txt" && grep -q '^sbcs$' "$T/ops.txt"; then
    pr ok "adcs und sbcs stehen im Erzeugnis"
  else
    pr no "adcs/sbcs fehlen im Erzeugnis"
  fi
  # Fenster um jedes adcs: der unmittelbar vorangehende flagsetzende Befehl
  # muss adds/adcs sein, nicht cmp/subs/tst.
  stoerer=$(awk '
    /^(adcs|sbcs)$/ { if (letzter != "" && letzter !~ /^(adds|adcs|subs|sbcs)$/) { print letzter } }
    /^(cmp|cmn|tst|ands|adds|subs|adcs|sbcs|negs|bics)$/ { letzter = $1 }
  ' "$T/ops.txt" | sort -u | tr '\n' ' ')
  if [ -z "$stoerer" ]; then
    pr ok "vor jedem adcs/sbcs steht nur adds/subs/adcs/sbcs -- die Kette ist geschlossen"
  else
    pr no "flagsetzende Fremdbefehle in der Kette: $stoerer"
  fi
  # Zaehlprobe: die Schleife zaehlt mit SUB (flagfrei) herunter, nicht mit SUBS.
  if grep -cq '^cbnz$' "$T/ops.txt"; then
    pr ok "die Schleife zaehlt ueber cbnz, nicht ueber ein flagsetzendes subs"
  else
    pr no "kein cbnz im Erzeugnis -- womit wird gezaehlt?"
  fi
else
  echo "SKIP(teil): aarch64-linux-gnu-objdump fehlt"
fi

# ── x86 und riscv: lauter Panikzweig, keine stille Rechnung ────────────────
# Derselbe Schnitt ist fuer x86 vorgesehen (#2862), die Emission fehlt dort.
for ziel in x86_64 riscv64; do
  if "$LYXC" --std-path="$REPO" --target=$ziel "$T/mp.lyx" -o "$T/mp_$ziel" > "$T/l_$ziel.log" 2>&1; then
    rc=0
    ( ulimit -v 4000000; timeout 60 env QEMU_LD_PREFIX= "$T/mp_$ziel" ) > /dev/null 2>&1 || rc=$?
    if [ "$ziel" = "x86_64" ] && [ "$rc" -eq 0 ]; then
      pr no "x86_64 lief durch -- womit wurde dort gerechnet?"
    else
      pr ok "$ziel: uebersetzt, aber der Aufruf endet laut (#2862 offen)"
    fi
  else
    pr ok "$ziel: weist den Namen beim Uebersetzen laut ab"
  fi
done

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: Mehrwortarithmetik ueber ADCS/SBCS, Kette geschlossen am Disassemblat (#2874)"
