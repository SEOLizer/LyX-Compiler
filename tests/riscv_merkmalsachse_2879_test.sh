#!/bin/bash
# #2879: RISC-V hatte keine ISA-Achse und das Erzeugnis sagte nicht die
# Wahrheit ueber seine Voraussetzungen:
#   * --target-cpu/@cpu kannten nur vier x86-Namen; auf RISC-V ist fast alles
#     optional (Zbb ist in RVA22U64 Pflicht, aber nicht zusicherbar);
#   * der Emitter nutzt unbedingt M und D, deklariert war nur lp64d, und eine
#     .riscv.attributes-Sektion mit dem ISA-String fehlte;
#   * e_flags trug EF_RISCV_RVC, obwohl jeder Befehl 32 Bit lang ist.
#
# Der Nachweis liegt am ERZEUGNIS (readelf -A, e_flags), nicht an der Tabelle:
# jeder deklarierbare Name EINZELN uebersetzt, der ISA-String gelesen -- und
# zwar beide Seiten (das Gesagte steht drin, das NICHT Gesagte steht nicht
# drin). Eine Zusage, die auch Unzugesagtes mitdeckt, ist die zu weite
# Zuordnung aus #1823/#1826.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

# Das Cross-readelf fehlt auf dem CI-Laeufer; das Wirts-readelf liest RISC-V-Attribute ebenso
# (gemessen: Tag_RISCV_arch und Flags). Erst wenn keines da ist, laut ueberspringen.
RE=riscv64-linux-gnu-readelf
command -v $RE >/dev/null 2>&1 || RE=readelf
if ! command -v $RE >/dev/null 2>&1; then echo "SKIP: kein readelf"; exit 77; fi
export LC_ALL=C
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/mini.lyx" <<'LYX'
import std.io;
fn main(): int64 { PrintLn("hallo"); return 0; }
LYX

BASIS="rv64i2p1_m2p0_f2p2_d2p2"
# Alle Namen in der Reihenfolge, in der der ISA-String sie schreibt.
ALLE="v zba zbb zbc zbkb zbkc zbkx zbs zknd zkne zknh zvbb zvkned"

arch() { "$RE" -A "$1" 2>/dev/null | sed -n 's/.*Tag_RISCV_arch: "\(.*\)".*/\1/p'; }
flags() { "$RE" -h "$1" 2>/dev/null | sed -n 's/.*Flags: *\(0x[0-9a-f]*\).*/\1/p'; }

# ── 1) Grundbestand: ohne Zusage genau RV64IMD, ohne RVC ────────────────────
"$LYXC" --std-path="$REPO" --target=riscv64 "$T/mini.lyx" -o "$T/b.bin" > "$T/l.log" 2>&1
a=$(arch "$T/b.bin")
if [ "$a" = "$BASIS" ]; then pr ok "ohne Zusage steht $BASIS am Erzeugnis"; else pr no "ISA-String ohne Zusage: '$a' (erwartet $BASIS)"; fi
f=$(flags "$T/b.bin")
if [ "$f" = "0x4" ]; then pr ok "e_flags = 0x4 (nur lp64d, kein EF_RISCV_RVC)"; else pr no "e_flags = '$f', erwartet 0x4 -- RVC behauptet komprimierte Befehle, die es nicht gibt"; fi
if ( ulimit -v 2000000; timeout 30 "$QEMU_RISCV64" -L /usr/riscv64-linux-gnu "$T/b.bin" 2>/dev/null | grep -q hallo ) 2>/dev/null; then
  pr ok "das Erzeugnis mit Attributsektion laeuft weiter (Emulator)"
else
  pr no "Erzeugnis laeuft nicht mehr unter dem Emulator"
fi

# ── 2) Jeder Name EINZELN: das Gesagte steht drin, nichts sonst ─────────────
for n in $ALLE; do
  "$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu="+$n" "$T/mini.lyx" -o "$T/o.bin" > "$T/l.log" 2>&1 \
    || { pr no "riscv64 weist --target-cpu=+$n ab: $(grep -m1 '^lyxc:' "$T/l.log")"; continue; }
  a=$(arch "$T/o.bin")
  case "$n" in
    zvbb|zvkned) erw="${BASIS}_v1p0_${n}1p0" ;;     # braucht V -- die benannte Implikation
    v)           erw="${BASIS}_v1p0" ;;
    *)           erw="${BASIS}_${n}1p0" ;;
  esac
  if [ "$a" = "$erw" ]; then pr ok "+$n ergibt genau $erw"; else pr no "+$n: '$a', erwartet '$erw' (zu weit oder zu eng)"; fi
done

# ── 3) Profile und Listen ───────────────────────────────────────────────────
chk() {   # name erwarteter-String
  "$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu="$1" "$T/mini.lyx" -o "$T/o.bin" > "$T/l.log" 2>&1 \
    || { pr no "--target-cpu=$1 abgewiesen: $(grep -m1 '^lyxc:' "$T/l.log")"; return; }
  a=$(arch "$T/o.bin")
  if [ "$a" = "$2" ]; then pr ok "--target-cpu=$1 -> $2"; else pr no "--target-cpu=$1: '$a', erwartet '$2'"; fi
}
chk rva22u64 "${BASIS}_zba1p0_zbb1p0_zbs1p0"
# RVA22U64 schreibt Zba/Zbb/Zbs vor; Zbc und die Kryptoerweiterungen sind dort
# optional und duerfen NICHT mitgedeckt sein.
chk rva23u64 "${BASIS}_v1p0_zba1p0_zbb1p0_zbs1p0_zvbb1p0"
chk "+zbs,+zba" "${BASIS}_zba1p0_zbs1p0"
chk "+zbb,+zbb" "${BASIS}_zbb1p0"

# ── 4) Beide Seiten: falsche Architektur / Tippfehler scheitern LAUT ────────
for t in "riscv64 avx2" "riscv64 +crc" "riscv64 +sve" "arm64 +zbb" "arm64 rva22u64" "x86_64 +zbb" "x86_64 rva23u64" "riscv64 +zbx" "riscv64 rva99u64" "riscv64 +zb"; do
  set -- $t
  if "$LYXC" --std-path="$REPO" --target="$1" --target-cpu="$2" "$T/mini.lyx" -o "$T/o.bin" > "$T/l.log" 2>&1; then
    pr no "--target=$1 --target-cpu=$2 wurde angenommen -- die Zusage kommt nirgends an"
  else
    pr ok "--target=$1 --target-cpu=$2 scheitert laut"
  fi
done

# ── 5) @cpu im Quelltext kennt die RISC-V-Namen und -Profile ────────────────
cat > "$T/attr.lyx" <<'LYX'
import std.io;
@cpu(+zbb, +zba)
fn rechne(a: int64): int64 { return a + 1; }
fn main(): int64 { Print(rechne(41)); Print("\n"); return 0; }
LYX
if "$LYXC" --std-path="$REPO" --target=riscv64 "$T/attr.lyx" -o "$T/a.bin" > "$T/l.log" 2>&1; then pr ok "@cpu(+zbb, +zba) wird geparst"; else pr no "@cpu(+zbb, +zba) scheitert: $(grep -m1 -i error "$T/l.log")"; fi
cat > "$T/attr2.lyx" <<'LYX'
fn main(): int64 { return 0; }
@cpu(+zbx)
fn x(): int64 { return 1; }
LYX
if "$LYXC" --std-path="$REPO" --target=riscv64 "$T/attr2.lyx" -o "$T/a2.bin" > "$T/l.log" 2>&1; then pr no "@cpu(+zbx) wurde angenommen"; else pr ok "@cpu(+zbx) scheitert laut"; fi

# ── 6) Die Tabelle selbst: Unabhaengigkeit der Bits ─────────────────────────
cat > "$T/tab.lyx" <<'LYX'
import src.backend.cpu_merkmale;
import std.io;
fn zeige(name: pchar, nl: int64) {
  var bit: int64 := CpuMerkmalBitAusName(name, nl);
  Print("BIT "); Print(bit); Print(" ");
  if (bit < 0) { Print(0); } else { Print(CpuMerkmalImpliziert(bit)); }
  Print("\n");
}
fn main(): int64 {
  zeige("+zbb"c, 4);
  zeige("+zbc"c, 4);
  zeige("+zbkc"c, 5);
  zeige("+zvkned"c, 7);
  zeige("+crc"c, 4);
  return 0;
}
LYX
if "$LYXC" --std-path="$REPO" "$T/tab.lyx" -o "$T/tab" > "$T/l.log" 2>&1; then
  out=$( ( ulimit -v 2000000; timeout 30 "$T/tab" ) 2>/dev/null )
  zbb=$(printf '%s\n' "$out" | sed -n 1p); zbc=$(printf '%s\n' "$out" | sed -n 2p)
  zbkc=$(printf '%s\n' "$out" | sed -n 3p); zvk=$(printf '%s\n' "$out" | sed -n 4p)
  crc=$(printf '%s\n' "$out" | sed -n 5p)
  # Bit 25 = 33554432; Bit 27 = 134217728; Bit 29 = 536870912
  # Bit 36 | Bit 34 = 68719476736 + 17179869184 = 85899345920
  [ "$zbb" = "BIT 25 33554432" ]  && pr ok "+zbb setzt nur sein eigenes Bit" || pr no "+zbb: '$zbb'"
  [ "$zbc" = "BIT 27 134217728" ] && pr ok "+zbc setzt weder Zbb noch Zbkc mit" || pr no "+zbc: '$zbc'"
  [ "$zbkc" = "BIT 29 536870912" ] && pr ok "+zbkc setzt weder Zbc noch Zbkb voraus (unabhaengig)" || pr no "+zbkc: '$zbkc'"
  [ "$zvk" = "BIT 36 85899345920" ] && pr ok "+zvkned setzt +v mit (Vektorkrypto braucht V)" || pr no "+zvkned: '$zvk'"
  # +crc bleibt Bit 8 (ARM) -- die RISC-V-Namen haben es nicht verschoben
  [ "$crc" = "BIT 8 256" ] && pr ok "+crc bleibt das ARM-Bit 8, die RISC-V-Namen haben nichts verschoben" || pr no "+crc: '$crc'"
else
  pr no "Tabellensonde uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"
fi

# ── 7) Gegenprobe gegen die Toolchain: dieselben Versionen wie gcc ──────────
if command -v riscv64-linux-gnu-gcc >/dev/null 2>&1; then
  echo 'int main(void){return 0;}' > "$T/c.c"
  for n in $ALLE; do
    arch_gcc=$(riscv64-linux-gnu-gcc -march="rv64imafd_$n" -mabi=lp64d -c "$T/c.c" -o "$T/c.o" 2>/dev/null && "$RE" -A "$T/c.o" | grep -o "_${n}[0-9]p[0-9]" | head -1)
    ours=$("$LYXC" --std-path="$REPO" --target=riscv64 --target-cpu="+$n" "$T/mini.lyx" -o "$T/o.bin" >/dev/null 2>&1; arch "$T/o.bin" | grep -o "_${n}[0-9]p[0-9]" | head -1)
    if [ -n "$arch_gcc" ] && [ "$arch_gcc" = "$ours" ]; then pr ok "Version von $n stimmt mit gcc ueberein ($ours)"; else pr no "Version von $n: gcc '$arch_gcc', lyxc '$ours'"; fi
  done
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: RISC-V-Merkmalsachse als Maske, ISA-String am Erzeugnis, kein RVC (#2879)"
