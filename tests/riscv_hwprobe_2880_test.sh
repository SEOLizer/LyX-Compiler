#!/bin/bash
# #2880: Laufzeiterkennung auf RISC-V. AT_HWCAP traegt dort nur die
# Einbuchstaben-Basis; Zbb, Zba, V, Zkne ... stehen in riscv_hwprobe
# (Systemaufruf 258, seit Linux 6.4). std/cpu/features_riscv.lyx fragt ihn und
# antwortet DREIWERTIG: 1 vorhanden, 0 nicht vorhanden, -1 nicht ermittelbar.
#
# Beide Richtungen, ausgefuehrt unter qemu-riscv64 (hier gilt qemu: es geht um
# KORREKTHEIT, nicht um Zeit): jede Erweiterung einzeln AN gegen alle anderen
# AUS. Ein Test, der nur "alles vorhanden" prueft, waere auch von "gibt immer
# alles zurueck" erfuellt (#1823).
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
if [ -z "$QEMU_RISCV64" ]; then echo "SKIP: kein qemu-riscv64"; exit 77; fi
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/hp.lyx" <<'LYX'
import std.io;
import std.cpu.features_riscv;
fn main(): int64 {
  var a: int64 := CpuRiscvHasZbb();
  var b: int64 := CpuRiscvHasZba();
  var c: int64 := CpuRiscvHasV();
  var d: int64 := CpuRiscvHasZbc();
  var e: int64 := CpuRiscvHasZkne();
  var f: int64 := CpuRiscvErkennbar();
  var g: int64 := CpuRiscvHwprobe(999);
  Print(a); Print(" "); Print(b); Print(" "); Print(c); Print(" "); Print(d); Print(" "); Print(e); Print(" "); Print(f); Print(" "); Print(g); Print("\n");
  return 0;
}
LYX

OFF="zba=false,zbb=false,zbs=false,zbc=false,zbkb=false,zbkc=false,zbkx=false,zknd=false,zkne=false,zknh=false,v=false"
"$LYXC" --std-path="$REPO" --target=riscv64 "$T/hp.lyx" -o "$T/hp" > "$T/l.log" 2>&1 || { echo "FAIL uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }
run() { ( ulimit -c 0; ulimit -v 2000000; timeout 30 "$QEMU_RISCV64" -cpu "$1" "$T/hp" 2>/dev/null ); }
# Spalten: Zbb Zba V Zbc Zkne Erkennbar Unbekannter-Schluessel
chk() { local got; got=$(run "$2"); if [ "$got" = "$3" ]; then pr ok "$1: $3"; else pr no "$1: gemessen '$got', erwartet '$3'"; fi; }
chk "alles aus"                 "rv64,$OFF"                      "0 0 0 0 0 1 -1"
chk "nur Zbb an"                "rv64,$OFF,zbb=true"             "1 0 0 0 0 1 -1"
chk "nur Zba an (Zbb bleibt 0)" "rv64,$OFF,zba=true"             "0 1 0 0 0 1 -1"
chk "nur Zkne an"               "rv64,$OFF,zkne=true"            "0 0 0 0 1 1 -1"
chk "nur Zbc an"                "rv64,$OFF,zbc=true"             "0 0 0 1 0 1 -1"
chk "nur V an"                  "rv64,$OFF,v=true,vlen=128"      "0 0 1 0 0 1 -1"
chk "Zbb+Zba+Zkne"              "rv64,$OFF,zbb=true,zba=true,zkne=true" "1 1 0 0 1 1 -1"

# Nicht ermittelbar, nicht "fehlt": auf x86 und arm64 gibt es den Aufruf nicht.
for tg in x86_64 arm64; do
  [ "$tg" = arm64 ] && [ -z "$QEMU_ARM64" ] && { echo "HINWEIS: kein arm64-Emulator -- $tg nicht gemessen"; continue; }
  "$LYXC" --std-path="$REPO" --target=$tg "$T/hp.lyx" -o "$T/hp_$tg" > "$T/l.log" 2>&1 || { pr no "$tg: Unit uebersetzt nicht ($(grep -m1 -i error "$T/l.log"))"; continue; }
  if [ "$tg" = x86_64 ]; then got=$( ( ulimit -c 0; "$T/hp_$tg" ) 2>/dev/null ); else got=$( ( ulimit -c 0; "$QEMU_ARM64" "$T/hp_$tg" ) 2>/dev/null ); fi
  if [ "$got" = "-1 -1 -1 -1 -1 0 -1" ]; then pr ok "$tg: alles 'nicht ermittelbar' (-1), Erkennbar 0"; else pr no "$tg: gemessen '$got'"; fi
done

# Der Aufruf selbst scheitert mit negativem Wert, wenn er abgelehnt wird
# (ungueltige Flags -> -EINVAL) -- das ist der Fall, den die Bibliothek als
# "nicht ermittelbar" meldet.
cat > "$T/bad.lyx" <<'LYX'
import std.io;
fn main(): int64 {
  var p: int64 := alloc(16);
  poke64(p, 4);
  poke64(p + 8, 0);
  var rc: int64 := riscv_hwprobe(p, 1, 0, 0, 65535);
  if (rc < 0) { PrintLn("ABGELEHNT"); } else { PrintLn("ANGENOMMEN"); }
  return 0;
}
LYX
"$LYXC" --std-path="$REPO" --target=riscv64 "$T/bad.lyx" -o "$T/bad" > "$T/l.log" 2>&1
got=$( ( ulimit -c 0; ulimit -v 2000000; timeout 30 "$QEMU_RISCV64" "$T/bad" ) 2>/dev/null )
[ "$got" = "ABGELEHNT" ] && pr ok "riscv_hwprobe mit ungueltigen Flags liefert einen Fehlerwert" || pr no "ungueltige Flags: '$got'"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: riscv_hwprobe-Erkennung dreiwertig, beide Richtungen (#2880)"
