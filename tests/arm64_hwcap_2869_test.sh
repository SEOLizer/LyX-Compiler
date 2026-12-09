#!/bin/bash
# #2869: std/cpu/features.lyx ist CPUID-only -- cpu_id ist auf arm64 die
# Konstante 0, also war cpu_leafVorhanden(1) falsch, also feats 0, also melden
# dort ALLE 23 CpuHasXXX() "nicht vorhanden". Das ist die sichere Antwort, aber
# sie ist ununterscheidbar von "nicht ermittelbar" -- ein kaputter
# Erkennungsweg haette ausgesehen wie eine CPU ohne Merkmale.
#
# std/cpu/features_arm.lyx liest statt CPUID AT_HWCAP/AT_HWCAP2 aus dem auxv
# und kennt DREI Antworten: 1, 0, CPU_ARM_UNBEKANNT (-1).
#
# Beide Seiten (#1823): ein Test, der nur zeigt, dass -cpu max die Merkmale
# meldet, waere auch von "gibt immer 1 zurueck" erfuellt. Darum zusaetzlich
# -cpu cortex-a53, das deutlich weniger kann, und die Gegenprobe gegen
# getauxval derselben Toolchain -- am Erzeugnis, nicht an einer nachgebauten
# Erwartung.
#
# qemu taugt hier, weil nur KORREKTHEIT geprueft wird. Keine Zahl in diesem
# Test ist eine Zeitaussage.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
# #2048: Emulatorname EINMAL ueber den Helfer, nicht selbst gesucht
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

if [ -z "$QEMU_ARM64" ]; then
  echo "SKIP: qemu-aarch64 fehlt"; exit 0
fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/hw.lyx" <<'LYX'
import std.cpu.features_arm;
import std.io;
fn z(n: pchar, v: int64) { PrintStr(n); PrintStr(" "); Print(v); PrintStr("\n"); }
fn main(): int64 {
  z("HWCAP"c, CpuArmHwcap());
  z("HWCAP2"c, CpuArmHwcap2());
  z("aes"c, CpuArmHasAES());
  z("pmull"c, CpuArmHasPMULL());
  z("sha2"c, CpuArmHasSHA2());
  z("sha512"c, CpuArmHasSHA512());
  z("crc32"c, CpuArmHasCRC32());
  z("lse"c, CpuArmHasLSE());
  z("dotprod"c, CpuArmHasDotProd());
  z("sve"c, CpuArmHasSVE());
  z("sve2"c, CpuArmHasSVE2());
  z("i8mm"c, CpuArmHasI8MM());
  z("erkennbar"c, CpuArmErkennbar());
  return 0;
}
LYX

if ! "$LYXC" --std-path="$REPO" --target=arm64 "$T/hw.lyx" -o "$T/hw_a64" > "$T/l.log" 2>&1; then
  echo "FAIL: arm64-Uebersetzung scheitert: $(grep -m1 -i error "$T/l.log")"; exit 1
fi
lauf() { ( ulimit -v 4000000; timeout 60 "$QEMU_ARM64" -L /usr/aarch64-linux-gnu -cpu "$1" "$T/hw_a64" ) 2>/dev/null; }
wert() { printf '%s\n' "$2" | awk -v k="$1" '$1==k{print $2}'; }

MAX=$(lauf max)
A53=$(lauf cortex-a53)

# ── 1) Mit Zusage: die Merkmale sind da ─────────────────────────────────────
for m in aes pmull sha2 sha512 crc32 lse dotprod sve sve2 i8mm; do
  v=$(wert "$m" "$MAX")
  if [ "$v" = "1" ]; then pr ok "-cpu max meldet $m"; else pr no "-cpu max meldet $m als '$v'"; fi
done

# ── 2) Ohne Zusage: dieselben Abfragen melden NICHT vorhanden ───────────────
# Sonst waere der Test auch von "gibt immer alles zurueck" erfuellt.
for m in sha512 lse dotprod sve sve2 i8mm; do
  v=$(wert "$m" "$A53")
  if [ "$v" = "0" ]; then pr ok "-cpu cortex-a53 meldet $m als nicht vorhanden"; else pr no "cortex-a53 meldet $m als '$v' -- erwartet 0"; fi
done
# a53 hat die Kryptoeinheit, aber kein SVE/LSE: die Erkennung unterscheidet
# also innerhalb desselben Laufs und gibt nicht pauschal 0.
if [ "$(wert crc32 "$A53")" = "1" ] && [ "$(wert sve "$A53")" = "0" ]; then
  pr ok "cortex-a53: crc32 ja, sve nein -- die Erkennung unterscheidet"
else
  pr no "cortex-a53: crc32=$(wert crc32 "$A53") sve=$(wert sve "$A53") -- pauschale Antwort"
fi
# Die beiden Woerter muessen sich ueberhaupt unterscheiden.
if [ -n "$(wert HWCAP "$MAX")" ] && [ "$(wert HWCAP "$MAX")" != "$(wert HWCAP "$A53")" ]; then
  pr ok "HWCAP unterscheidet die CPU-Modelle ($(wert HWCAP "$MAX") vs $(wert HWCAP "$A53"))"
else
  pr no "HWCAP ist fuer beide Modelle gleich -- der Wert kommt nicht aus dem auxv"
fi
if [ "$(wert erkennbar "$MAX")" = "1" ]; then
  pr ok "CpuArmErkennbar() meldet 1 auf arm64"
else
  pr no "CpuArmErkennbar() meldet $(wert erkennbar "$MAX") auf arm64"
fi

# ── 3) Gegenprobe gegen getauxval derselben Toolchain ───────────────────────
# Am Erzeugnis: ein C-Programm der Cross-Toolchain liest dieselben beiden
# Woerter. Eine nachgebaute Erwartung wuerde nur die eigene Rechnung pruefen.
if command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then
  cat > "$T/hw.c" <<'EOF'
#include <sys/auxv.h>
#include <stdio.h>
int main(void){ printf("HWCAP %lu\nHWCAP2 %lu\n",(unsigned long)getauxval(16),(unsigned long)getauxval(26)); return 0; }
EOF
  if aarch64-linux-gnu-gcc -O2 -static -o "$T/hw_c" "$T/hw.c" > "$T/cc.log" 2>&1; then
    for c in max cortex-a53 cortex-a72; do
      cc_out=$( ( ulimit -v 4000000; timeout 60 "$QEMU_ARM64" -L /usr/aarch64-linux-gnu -cpu $c "$T/hw_c" ) 2>/dev/null )
      lyx_out=$(lauf $c)
      c1=$(wert HWCAP "$cc_out");  c2=$(wert HWCAP2 "$cc_out")
      l1=$(wert HWCAP "$lyx_out"); l2=$(wert HWCAP2 "$lyx_out")
      if [ -n "$c1" ] && [ "$c1" = "$l1" ] && [ "$c2" = "$l2" ]; then
        pr ok "-cpu $c: dieselben Woerter wie getauxval ($c1/$c2)"
      else
        pr no "-cpu $c: getauxval $c1/$c2, Lyx $l1/$l2"
      fi
    done
  else
    echo "SKIP(teil): aarch64-linux-gnu-gcc uebersetzt nicht"
  fi
else
  echo "SKIP(teil): aarch64-linux-gnu-gcc fehlt -- Gegenprobe entfaellt"
fi

# ── 4) x86: NICHT ermittelbar, und zwar unterscheidbar von "fehlt" ──────────
# Der auxv steht auf x86-64 genauso da und AT_HWCAP ist genauso gefuellt -- nur
# bedeuten die Bits dort etwas anderes. Eine Zahl zurueckzugeben, die wie eine
# Antwort aussieht, waere der stille Default.
if "$LYXC" --std-path="$REPO" "$T/hw.lyx" -o "$T/hw_x86" > "$T/l2.log" 2>&1; then
  x_out=$( ( ulimit -v 2000000; timeout 60 "$T/hw_x86" ) 2>/dev/null )
  if [ "$(wert HWCAP "$x_out")" = "-1" ] && [ "$(wert aes "$x_out")" = "-1" ] && [ "$(wert erkennbar "$x_out")" = "0" ]; then
    pr ok "x86-64: nicht ermittelbar (-1), nicht 'Merkmal fehlt' (0)"
  else
    pr no "x86-64: HWCAP=$(wert HWCAP "$x_out") aes=$(wert aes "$x_out") erkennbar=$(wert erkennbar "$x_out")"
  fi
else
  pr no "x86-64-Uebersetzung der Unit scheitert: $(grep -m1 -i error "$T/l2.log")"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: AT_HWCAP-Erkennung auf arm64 beidseitig belegt, gegen getauxval gegengerechnet (#2869)"
