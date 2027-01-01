#!/bin/bash
# #2871: fma(a,b,c) senkte auf JEDEM Nicht-x86-Ziel auf IRO_PANIC, obwohl
# FMADD/FMSUB auf AArch64 Grundbestand sind (FP ist im A-Profil Pflicht).
# std/fma.lyx nahm deshalb auf ARM den 106-Bit-Softwareweg -- richtig
# gerechnet, aber die Hardware lag brach.
#
# Gemessen wird die WIRKUNG, nicht das Vorhandensein eines Befehls:
#   - Bitgleichheit Hardwareweg gegen den ausgerechneten Weg (die Zusage von
#     fma ist GENAU EINE Rundung, das Ergebnis ist also eindeutig),
#   - Grenzfaelle, bei denen sich eine Rundung von zwei unterscheidet -- ohne
#     die waere der Test auch von `a*b + c` erfuellt,
#   - riscv64 rechnet den direkten Aufruf ebenfalls (#4162).
#
# qemu ist hier gueltige Evidenz, weil nur Korrektheit geprueft wird. Keine
# Zahl in diesem Test ist eine Zeitaussage (env:aurum:cross_toolchains).
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
# #2048: Emulatorname EINMAL ueber den Helfer, nicht selbst gesucht
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

if [ -z "$QEMU_ARM64" ]; then
  echo "SKIP qemu-aarch64 fehlt"; echo "--- 0 PASS, 0 FAIL"; exit 0
fi

cat > "$T/probe.lyx" <<'LYX'
import std.fma;
import std.io;

fn zeige(name: pchar, a: f64, b: f64, c: f64) {
  FmaNurSoftware(1);
  var soft: f64 := MathFma(a, b, c);
  FmaNurSoftware(0);
  var hw: f64 := MathFma(a, b, c);
  var naiv: f64 := a * b + c;
  Print(name); Print(" ");
  Print(F64Bits(hw)); Print(" ");
  Print(F64Bits(soft)); Print(" ");
  Print(F64Bits(naiv)); Print("\n");
}

fn main(): int64 {
  var a1: f64 := 1.0 + BitsF64(0x3CB0000000000000);   // 1 + 2^-52
  zeige("Z exakt_null"c, a1, a1, 0.0 - (a1 * a1));
  zeige("Z halbe_hoehe"c, BitsF64(0x3FF0000000000001), BitsF64(0x3FF0000000000001), 0.0);
  zeige("Z subnormal"c, BitsF64(0x0000000000000001), 0.5, 0.0);
  zeige("Z ueberlauf"c, BitsF64(0x7FE0000000000000), 2.0, BitsF64(0xFFE0000000000000));
  zeige("Z gewoehnlich"c, 3.0, 7.0, 11.0);
  // NaN und unendlich: auch dort dasselbe Bitmuster wie der exakte Weg.
  zeige("Z inf_mal_null"c, BitsF64(0x7FF0000000000000), 0.0, 1.0);
  zeige("Z nan"c, BitsF64(0xFFF8000000000001), 1.0, 1.0);
  zeige("Z inf"c, BitsF64(0x7FF0000000000000), 2.0, 1.0);
  return 0;
}
LYX

cat > "$T/direkt.lyx" <<'LYX'
import std.io;
fn main(): int64 {
  var r: f64 := fma(3.0, 7.0, 11.0);
  Print("ERGEBNIS "); Print(r); Print("\n");
  return 0;
}
LYX

"$LYXC" --std-path="$REPO" --target=arm64 "$T/probe.lyx" -o "$T/probe_arm" > "$T/b1.log" 2>&1
if [ ! -x "$T/probe_arm" ]; then
  echo "FAIL Sonde uebersetzt nicht fuer arm64:"; tail -5 "$T/b1.log"
  echo "--- $PASS PASS, $((FAIL+1)) FAIL"; exit 1
fi

out=$( ( ulimit -v 4000000; timeout 120 "$QEMU_ARM64" -L /usr/aarch64-linux-gnu "$T/probe_arm" ) 2>/dev/null )

# 1) Bitgleichheit Hardware gegen Software, Fall fuer Fall.
nanart() { if [ $(( ($1 >> 52) & 2047 )) -eq 2047 ] && [ $(( $1 & 4503599627370495 )) -ne 0 ]; then echo NaN; else echo "$1"; fi; }
n=0
while read -r _z name hw soft naiv; do
  [ -z "$name" ] && continue
  n=$((n+1))
  # NaN-Nutzlast ist nicht zugesagt: FMADD auf AArch64 reicht sie durch.
  if [ "$name" = nan ]; then hw=$(nanart "$hw"); soft=$(nanart "$soft"); fi
  if [ "$hw" = "$soft" ]; then
    pr ok "$name: Hardwareweg bitgleich zum exakten Weg ($hw)"
  else
    pr no "$name: hw=$hw soft=$soft -- FMADD liefert nicht dieselbe eine Rundung"
  fi
done <<EOF
$(printf '%s\n' "$out" | sed -n 's/^Z /Z /p')
EOF
if [ "$n" -ne 8 ]; then
  pr no "erwartet 8 Faelle, gemessen $n -- die Sonde lief nicht durch"
fi

# 2) Der Test muss diskriminieren: in mindestens zwei Faellen unterscheidet
#    sich die eine Rundung von `a*b + c`. Ohne diese Pruefung waere der Test
#    oben auch von einer Multiplikation plus Addition erfuellt.
anders=$(printf '%s\n' "$out" | awk '$1=="Z" && ($3 "")!=($5 "") {n++} END{print n+0}')
if [ "$anders" -ge 2 ]; then
  pr ok "$anders Faelle unterscheiden sich von a*b + c (Test diskriminiert)"
else
  pr no "nur $anders Fall/Faelle weichen von a*b + c ab -- der Test wuerde zwei Rundungen nicht bemerken"
fi

# 3) Der Befehl steht wirklich im Erzeugnis. Lyx-Erzeugnisse haben keine
#    Sektionen, objdump -d meldet 0 (project_lyx_erzeugnis_ohne_sektionen) --
#    darum -D -b binary.
if command -v aarch64-linux-gnu-objdump >/dev/null 2>&1; then
  nf=$(aarch64-linux-gnu-objdump -D -b binary -m aarch64 "$T/probe_arm" 2>/dev/null | grep -c '\bfmadd\b')
  if [ "${nf:-0}" -ge 1 ]; then
    pr ok "FMADD steht im Erzeugnis ($nf Stelle(n))"
  else
    pr no "kein FMADD im Erzeugnis -- die Emission greift nicht"
  fi
else
  echo "SKIP objdump-Pruefung: aarch64-linux-gnu-objdump fehlt"
fi

# 4) Der direkte Aufruf rechnet richtig: 3*7 + 11 = 32.
"$LYXC" --std-path="$REPO" --target=arm64 "$T/direkt.lyx" -o "$T/d_arm" >> "$T/b1.log" 2>&1
if [ -x "$T/d_arm" ]; then
  d=$( ( ulimit -v 4000000; timeout 120 "$QEMU_ARM64" -L /usr/aarch64-linux-gnu "$T/d_arm" ) 2>/dev/null )
  case "$d" in
    *"ERGEBNIS 32"*) pr ok "direkter Aufruf: fma(3,7,11) = 32" ;;
    *) pr no "direkter Aufruf lieferte '$d', erwartet 32" ;;
  esac
else
  pr no "direkte Sonde uebersetzt nicht fuer arm64"
fi

# 5) riscv64 hat FMADD.D (#4162): derselbe direkte Aufruf rechnet dort.
"$LYXC" --std-path="$REPO" --target=riscv64 "$T/direkt.lyx" -o "$T/d_rv" >> "$T/b1.log" 2>&1
if [ ! -x "$T/d_rv" ]; then
  pr no "riscv64 uebersetzt die Einheit nicht"
elif [ -n "$QEMU_RISCV64" ]; then
  d=$( ( ulimit -v 4000000; timeout 120 "$QEMU_RISCV64" -L /usr/riscv64-linux-gnu "$T/d_rv" ) 2>/dev/null )
  case "$d" in
    *"ERGEBNIS 32"*) pr ok "riscv64: fma(3,7,11) = 32" ;;
    *) pr no "riscv64 lieferte '$d', erwartet 32" ;;
  esac
else
  echo "SKIP riscv: qemu-riscv64 fehlt"
fi

# 5b) #4191: std.fma nimmt auf riscv64 FMADD.D, bitgleich zum exakten Weg.
"$LYXC" --std-path="$REPO" --target=riscv64 "$T/probe.lyx" -o "$T/probe_rv" >> "$T/b1.log" 2>&1
if [ ! -x "$T/probe_rv" ]; then
  pr no "riscv64 uebersetzt die MathFma-Sonde nicht"
elif [ -n "$QEMU_RISCV64" ]; then
  rv=$( ( ulimit -v 4000000; timeout 120 "$QEMU_RISCV64" -L /usr/riscv64-linux-gnu "$T/probe_rv" ) 2>/dev/null )
  ok=$(printf '%s\n' "$rv" | awk '$1=="Z" && ($3 "")==($4 "") {n++} END{print n+0}')
  if [ "$ok" -eq 8 ]; then
    pr ok "riscv64: 8 Faelle Hardwareweg bitgleich zum exakten Weg"
  else
    pr no "riscv64: nur $ok von 8 bitgleich: $rv"
  fi
  # Der Befehl muss LAUFEN: im Erzeugnis steht er auch im toten Zweig.
  # qemu -d in_asm nennt nur uebersetzte (= betretene) Bloecke.
  ( ulimit -v 4000000; timeout 120 "$QEMU_RISCV64" -L /usr/riscv64-linux-gnu -d in_asm -D "$T/rv.asm" "$T/probe_rv" ) >/dev/null 2>&1
  nf=$(grep -c 'fmadd\.d' "$T/rv.asm" 2>/dev/null)
  if [ "${nf:-0}" -ge 1 ]; then pr ok "riscv64: MathFma fuehrt fmadd.d aus"
  else pr no "riscv64: fmadd.d laeuft nicht -- std.fma rechnet in Software"; fi
else
  echo "SKIP riscv: qemu-riscv64 fehlt"
fi

# 6) windows-arm64 teilt den Rumpf (_builtinOhneOS). Wer nur den Linux-Zweig
#    versorgt, baut die klassische zweite Stelle (#1799, #1803, #1806).
"$LYXC" --std-path="$REPO" --target=windows-arm64 "$T/direkt.lyx" -o "$T/d_win" >> "$T/b1.log" 2>&1
if [ -s "$T/d_win" ]; then
  pr ok "windows-arm64 uebersetzt den Aufruf (gemeinsamer Rumpf, #2795)"
else
  pr no "windows-arm64 uebersetzt den fma-Aufruf nicht -- Windows-Zweig nicht nachgezogen"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: FMADD auf AArch64 bitgleich zur einen Rundung (#2871), riscv64 rechnet (#4162)"
