#!/bin/bash
# #2868: --target-cpu und @cpu kannten genau vier Werte -- baseline, sse4,
# avx2, avx512. Die Profilachse war also nicht ARM-tauglich erweiterbar,
# sondern x86-BENANNT: selbst wenn der arm64-Emitter AESE koennte, gaebe es
# keinen Weg, die Zusage zu formulieren, auf die sich das Gate stuetzt.
#
# Der eigentliche Inhalt des Issues ist aber die Auswertung: cg_cpuHat
# verglich eine STUFE (`fnCpuStufe >= stufe`). Auf x86 traegt das, weil die
# Stufen aufsteigend gedacht sind. Auf AArch64 ist es falsch -- FEAT_CRC32 ist
# ab Armv8.1 Pflicht, FEAT_AES OPTIONAL, FEAT_SVE und FEAT_DotProd
# unabhaengig. Ein Stufenmodell waere dort dieselbe zu weite Zusage wie die
# Praefixpruefung aus #1823: aus @cpu(+crc) wuerde ein emittiertes AESE, und
# das faellt erst am Geraet auf, mit SIGILL.
#
# Geprueft wird deshalb BEIDES: dass die richtigen Namen angenommen werden UND
# dass die falschen laut scheitern; dazu die Unabhaengigkeit der Bits und die
# Bitgleichheit des x86-Bestands.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
# #2048: Emulatorname EINMAL ueber den Helfer, nicht selbst gesucht
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/mini.lyx" <<'LYX'
import std.io;
fn main(): int64 { PrintLn("hallo"); return 0; }
LYX

# ── 1) Jeder deklarierbare ARM-Name EINZELN, gegen arm64 ────────────────────
# Einzeln und nicht als Liste: eine Tabelle, die in einem Rutsch durchgeht,
# verdeckt den einen Namen, der nicht ankommt (#1823, #1826).
for n in +crc +aes +pmull +sha2 +sha512 +dotprod +i8mm +bf16 +fp16 +rng +sve +sve2 +lse +crypto; do
  if "$LYXC" --std-path="$REPO" --target=arm64 --target-cpu="$n" "$T/mini.lyx" -o "$T/o.bin" > "$T/l.log" 2>&1; then
    pr ok "arm64 nimmt --target-cpu=$n"
  else
    pr no "arm64 weist --target-cpu=$n ab: $(grep -m1 '^lyxc:' "$T/l.log")"
  fi
done

# ── 2) Dieselben vier x86-Namen bleiben ─────────────────────────────────────
for n in baseline sse4 avx2 avx512; do
  if "$LYXC" --std-path="$REPO" --target-cpu="$n" "$T/mini.lyx" -o "$T/o.bin" > "$T/l.log" 2>&1; then
    pr ok "x86-64 nimmt --target-cpu=$n"
  else
    pr no "x86-64 weist --target-cpu=$n ab: $(grep -m1 '^lyxc:' "$T/l.log")"
  fi
done

# ── 3) Beide Seiten: Name der FALSCHEN Architektur scheitert LAUT ───────────
# Still als baseline durchzugehen waere der Fall, in dem der Nutzer eine Zusage
# gegeben zu haben glaubt, die nirgends ankommt.
if "$LYXC" --std-path="$REPO" --target=arm64 --target-cpu=avx2 "$T/mini.lyx" -o "$T/o.bin" > "$T/l.log" 2>&1; then
  pr no "--target=arm64 --target-cpu=avx2 wurde angenommen -- die Zusage kommt nirgends an"
else
  if grep -q "falschen Architektur" "$T/l.log"; then
    pr ok "arm64 + avx2 scheitert mit Begruendung"
  else
    pr no "arm64 + avx2 scheitert, aber ohne die Ursache zu nennen: $(head -2 "$T/l.log")"
  fi
fi
if "$LYXC" --std-path="$REPO" --target=x86_64 --target-cpu=+crc "$T/mini.lyx" -o "$T/o.bin" > "$T/l.log" 2>&1; then
  pr no "--target=x86_64 --target-cpu=+crc wurde angenommen"
else
  pr ok "x86_64 + \"+crc\" scheitert laut"
fi
if "$LYXC" --std-path="$REPO" --target=arm64 --target-cpu=+blubb "$T/mini.lyx" -o "$T/o.bin" > "$T/l.log" 2>&1; then
  pr no "unbekannter Merkmalsname wurde angenommen"
else
  pr ok "unbekannter Name scheitert laut"
fi
# Ein Ziel ohne Achse darf nicht stillschweigend etwas anderes bauen.
if "$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu=+crc "$T/mini.lyx" -o "$T/o.bin" > "$T/l.log" 2>&1; then
  pr no "riscv64 nahm --target-cpu=+crc an, obwohl es dort keine Achse gibt"
else
  pr ok "Ziel ohne Merkmalsachse scheitert laut (riscv64)"
fi

# ── 4) @cpu(...) im Quelltext kennt die ARM-Namen ───────────────────────────
cat > "$T/attr.lyx" <<'LYX'
import std.io;
@cpu(+crc, +aes)
fn rechne(a: int64): int64 { return a + 1; }
fn main(): int64 { Print(rechne(41)); Print("\n"); return 0; }
LYX
if "$LYXC" --std-path="$REPO" --target=arm64 "$T/attr.lyx" -o "$T/a.bin" > "$T/l.log" 2>&1; then
  pr ok "@cpu(+crc, +aes) wird geparst"
else
  pr no "@cpu(+crc, +aes) scheitert: $(grep -m1 -i error "$T/l.log")"
fi
cat > "$T/attr2.lyx" <<'LYX'
fn main(): int64 { return 0; }
@cpu(+blubb)
fn x(): int64 { return 1; }
LYX
if "$LYXC" --std-path="$REPO" --target=arm64 "$T/attr2.lyx" -o "$T/a2.bin" > "$T/l.log" 2>&1; then
  pr no "@cpu(+blubb) wurde angenommen -- ein Tippfehler wuerde still die Erzeugung aendern"
else
  pr ok "@cpu(+blubb) scheitert laut"
fi

# ── 5) Unabhaengigkeit der Bits, am Verhalten des Gates ─────────────────────
# Die Maske liegt nicht im Erzeugnis, solange kein Befehl an ihr haengt
# (#2872/#2873/#2878 bringen die ersten). Messbar ist die Zusage aber ueber die
# Implikationen: +sve2 MUSS +sve mitsetzen, +sha512 MUSS +sha2 mitsetzen, und
# +crc darf WEDER aes NOCH sve mitsetzen. Dafuer eine Sonde auf die Tabelle
# selbst -- sie ist die eine Stelle, von der Kommandozeile, Parser und Backend
# lesen.
cat > "$T/tab.lyx" <<'LYX'
import src.backend.cpu_merkmale;
import std.io;

fn zeige(name: pchar, nl: int64) {
  var bit: int64 := CpuMerkmalBitAusName(name, nl);
  Print("BIT ");
  Print(bit);
  Print(" ");
  if (bit < 0) { Print(0); } else { Print(CpuMerkmalImpliziert(bit)); }
  Print(" ");
  Print(CpuMerkmalSammelname(name, nl));
  Print("\n");
}

fn main(): int64 {
  zeige("+crc"c, 4);
  zeige("+sve2"c, 5);
  zeige("+sha512"c, 7);
  zeige("avx512"c, 6);
  zeige("+sv"c, 3);
  zeige("+crypto"c, 7);
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/tab.lyx" -o "$T/tab" > "$T/l.log" 2>&1; then
  out=$( ( ulimit -v 2000000; timeout 30 "$T/tab" ) 2>/dev/null )
  # Zeilen: BIT <bit> <implizierte Maske> <Sammelmaske>
  crc=$(printf '%s\n' "$out"   | sed -n '1p')
  sve2=$(printf '%s\n' "$out"  | sed -n '2p')
  sha512=$(printf '%s\n' "$out"| sed -n '3p')
  avx512=$(printf '%s\n' "$out"| sed -n '4p')
  kurz=$(printf '%s\n' "$out"  | sed -n '5p')
  krypto=$(printf '%s\n' "$out"| sed -n '6p')

  # +crc = Bit 8 -> Maske 256, und NUR das
  if [ "$crc" = "BIT 8 256 0" ]; then
    pr ok "+crc setzt genau sein eigenes Bit (256), kein aes, kein sve"
  else
    pr no "+crc: erwartet 'BIT 8 256 0', gemessen '$crc' -- eine zu weite Zusage"
  fi
  # +sve2 = Bit 19 -> 2^19 | 2^18 = 524288 + 262144 = 786432
  if [ "$sve2" = "BIT 19 786432 0" ]; then
    pr ok "+sve2 setzt +sve mit (FEAT_SVE2 setzt FEAT_SVE voraus)"
  else
    pr no "+sve2: erwartet 'BIT 19 786432 0', gemessen '$sve2'"
  fi
  # +sha512 = Bit 12 -> 4096 | 2048 = 6144
  if [ "$sha512" = "BIT 12 6144 0" ]; then
    pr ok "+sha512 setzt +sha2 mit, aber NICHT +aes"
  else
    pr no "+sha512: erwartet 'BIT 12 6144 0', gemessen '$sha512'"
  fi
  # avx512 = Bit 3 -> 8|4|2|1 = 15 (die x86-Kette bleibt)
  if [ "$avx512" = "BIT 3 15 0" ]; then
    pr ok "avx512 deckt avx2/sse4/baseline weiter mit (x86-Kette unveraendert)"
  else
    pr no "avx512: erwartet 'BIT 3 15 0', gemessen '$avx512'"
  fi
  # Praefix: "+sv" ist KEIN Name und darf +sve nicht treffen
  if [ "$kurz" = "BIT -1 0 0" ]; then
    pr ok "'+sv' trifft nicht '+sve' (exakte Namen, keine Praefixpruefung)"
  else
    pr no "'+sv' wurde aufgeloest: '$kurz' -- Praefixpruefung, genau der Fehler aus #1823"
  fi
  # +crypto ist kein Bit, sondern eine Maske: aes|pmull|sha2 = 512+1024+2048
  if [ "$krypto" = "BIT -1 0 3584" ]; then
    pr ok "+crypto ist ein Sammelname fuer aes|pmull|sha2 (3584), kein eigenes Bit"
  else
    pr no "+crypto: erwartet 'BIT -1 0 3584', gemessen '$krypto'"
  fi
else
  pr no "Tabellensonde uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: ARM-Merkmalsachse als Maske, exakte Namen, Familienpruefung beidseitig (#2868)"
