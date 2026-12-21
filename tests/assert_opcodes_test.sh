#!/usr/bin/env bash
# tests/assert_opcodes_test.sh — #1339, Teil 2: die Zusicherungen.
#
# `ir_lower` erzeugt IRO_ASSERT_NOT_ZERO vor JEDER Division, damit eine Null
# zu einem kontrollierten Abbruch führt statt zu SIGFPE. Behandelt hat den
# Opcode ausser dem lyxos-Backend keines — er verschwand lautlos, und die
# Division lief ungeprüft.
#
# Sichtbar wurde das erst durch die Opcode-Prüfung aus dem ersten Teil von
# #1339: seither scheiterte eine simple Division für arm64, riscv, arm-cm4
# und esp32 mit "kennt Opcode 159 nicht". Dieser Test hält beides fest — dass
# Division wieder übersetzt, und dass die Prüfbefehle wirklich im Code stehen.
#
# WICHTIG zur Aussagekraft: auf diesem Rechner lässt sich kein arm64-, riscv-
# oder Cortex-M-Binary AUSFÜHREN (kein qemu-user installiert). Die Prüfung
# erfolgt deshalb an den Bytes: die Sprung- und Abbruchsequenz muss im
# erzeugten Code vorkommen. Das belegt die Emission, nicht das Laufverhalten —
# und genau das steht hier, statt einen Laufzeitnachweis vorzutäuschen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# #1789: KEINE Speicherauszüge. Die Zusicherungen loesen ILL aus, das Programm
# stirbt also planmaessig mit SIGILL — und der Kern-Dump laeuft hier ueber
# `apport` (core_pattern ist ein Pipe-Handler). Unter Last dauert das laenger
# als der Zeitdeckel, und der Testfall meldete 124 statt 132: ein Flackern, das
# nichts ueber den Compiler aussagt. Mit Limit 0 ruft der Kern den Dumper gar
# nicht erst auf.
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# Operanden als Parameter: mit Konstanten faltet SCCP (#3153) die Division weg.
printf 'fn d(a: int64, b: int64): int64 { return a / b; }\nfn main(): int64 { return d(10, 2); }\n' > "$TMP/div.lyx"

# ===========================================================================
# Division uebersetzt wieder — auf den Zielen, die eine gepruefte Kodierung haben
# ===========================================================================

# esp32 seit #1789 mit dabei: die Basis-ISA hat keinen Divisionsbefehl, also
# eine Softwareroutine — damit auf JEDEM Xtensa-Kern richtig und nicht nur auf
# denen mit der optionalen DIV32-Erweiterung.
. "$(dirname "$0")/lib/qemu.sh"
for t in arm64 riscv arm-cm4 esp32; do
  rm -f "$TMP/d_$t"
  if "$LYXC" --std-path="$ROOT" "$TMP/div.lyx" --target=$t -o "$TMP/d_$t" >/dev/null 2>&1; then
    ok "Division uebersetzt fuer $t"
  else
    no "Division uebersetzt fuer $t" "$("$LYXC" --std-path="$ROOT" "$TMP/div.lyx" --target=$t -o "$TMP/d_$t" 2>&1 | head -1)"
  fi
done

# #1789: Hier stand die Gegenprobe, dass xtensa die Zusicherung LAUT ablehnt.
# Die Begruendung ("ausser `nop` keine gegen die eigene Byte-Konvention
# gepruefte Kodierung") ist mit #1786 hinfaellig geworden: BRI12 und J sind
# gegen den Disassembler belegt, und ILL ist im Lauf nachgewiesen (SIGILL).
#
# Geprueft wird deshalb jetzt die WIRKUNG statt der Ablehnung: die Zusicherung
# muss ausloesen. Das ist der tragfaehigere Nachweis — ein Test, dessen gruener
# Zustand eine fehlende Faehigkeit voraussetzt, verrottet mit dem naechsten
# Ausbau (in dieser Sitzung viermal passiert).
. "$(dirname "$0")/lib/qemu.sh"   # #2048: beide Paketnamen
QEMU_XT="$QEMU_XTENSA"
HUELLE_XT="$ROOT/tests/lib/xtensa_huelle.py"
printf 'fn main(): int64 { var a: int64 := 10; var b: int64 := 0; return a / b; }\n' > "$TMP/div0.lyx"
if ! "$LYXC" --std-path="$ROOT" "$TMP/div0.lyx" --target=esp32 -o "$TMP/d0_xt" >/dev/null 2>&1; then
  no "xtensa: Division durch 0 loest die Zusicherung aus" "uebersetzt nicht"
elif [ -z "$QEMU_XT" ]; then
  ok "xtensa: Division durch 0 uebersetzt (qemu fehlt, nicht ausgefuehrt)"
elif ! python3 "$HUELLE_XT" "$TMP/d0_xt" "$TMP/d0.run" >/dev/null 2>&1; then
  no "xtensa: Division durch 0 loest die Zusicherung aus" "Huelle scheiterte"
else
  timeout 10 "$QEMU_XT" "$TMP/d0.run" >/dev/null 2>&1; rc0=$?
  # 132 = SIGILL: ILL hat ausgeloest, das Programm ist NICHT weitergelaufen.
  if [ "$rc0" -eq 132 ]; then ok "xtensa: Division durch 0 loest die Zusicherung aus"
  else no "xtensa: Division durch 0 loest die Zusicherung aus" "rc=$rc0, erwartet 132"; fi
fi

# ===========================================================================
# Die Pruefbefehle stehen wirklich im Code
# ===========================================================================

# Ein Test auf "uebersetzt" allein waere auch gruen, wenn der Opcode wieder
# stillschweigend verschwaende — er stuende ja bloss in der Liste. Deshalb die
# Bytes.
hat_muster() { # name, datei, hexmuster (little endian, wie im Code)
  if [ ! -f "$2" ]; then no "$1" "kein Binary"; return; fi
  if od -An -tx1 "$2" | tr -d ' \n' | grep -q "$3"; then ok "$1"
  else no "$1" "Muster $3 fehlt im erzeugten Code"; fi
}

# assertNotZero auf arm64/riscv64: seit #3535 bedingter Sprung + IRO_PANIC mit
# Meldung (vorher stummer Abbruch im Backend-Rumpf). Gemessen wird die WIRKUNG,
# beide Seiten: 0 bricht mit Meldung ab, 1 laeuft durch.
printf 'fn z(b: int64): int64 { assertNotZero(b); return b; }\nfn main(): int64 { return z(1) - 1; }\n' > "$TMP/anz.lyx"
printf 'fn z(b: int64): int64 { assertNotZero(b); return b; }\nfn main(): int64 { return z(0); }\n' > "$TMP/anz0.lyx"
for t in arm64 riscv; do
  [ $t = arm64 ] && emu="$QEMU_ARM64" || emu="$QEMU_RISCV64"
  if [ -z "$emu" ]; then no "$t: assertNotZero" "qemu fehlt"; continue; fi
  rm -f "$TMP/z1" "$TMP/z0"
  "$LYXC" --std-path="$ROOT" "$TMP/anz.lyx" --target=$t -o "$TMP/z1" >/dev/null 2>&1
  "$LYXC" --std-path="$ROOT" "$TMP/anz0.lyx" --target=$t -o "$TMP/z0" >/dev/null 2>&1
  (exec timeout 30 "$emu" "$TMP/z1") >/dev/null 2>&1; rc=$?
  if [ $rc -eq 0 ]; then ok "$t: assertNotZero(1) laeuft durch"; else no "$t: assertNotZero(1)" "rc=$rc"; fi
  meld="$( (exec timeout 30 "$emu" "$TMP/z0") 2>&1 >/dev/null )"; rc=$?
  if [ $rc -eq 1 ] && [ "$meld" = "zero value" ]; then ok "$t: assertNotZero(0) bricht mit Meldung ab"
  else no "$t: assertNotZero(0)" "rc=$rc meldung='$meld'"; fi
done

# arm64/riscv seit #3460: die Pruefung steckt im Divisionsbefehl selbst und
# bricht mit SIGFPE ab. Muster: CMN x1,#1 (B100043F) bzw. SLLI t2,t2,63.
hat_muster "arm64: Division prueft den Divisor" "$TMP/d_arm64" "3f0400b1"
hat_muster "riscv: Division prueft MIN / -1"    "$TMP/d_riscv" "9393f303"

# Wirkung: durch 0 und MIN / -1 enden mit rc 136 wie auf x86-64.
printf 'fn d(a: int64, b: int64): int64 { return a / b; }\nfn main(): int64 { return d(10, 0); }\n' > "$TMP/f0.lyx"
printf 'fn d(a: int64, b: int64): int64 { return a %% b; }\nfn main(): int64 { return d(0x8000000000000000, 0 - 1); }\n' > "$TMP/fm.lyx"
for t in arm64 riscv; do
  [ $t = arm64 ] && emu="$QEMU_ARM64" || emu="$QEMU_RISCV64"
  if [ -z "$emu" ]; then no "$t: rc 136" "qemu fehlt"; continue; fi
  for f in f0 fm; do
    rm -f "$TMP/$f"
    "$LYXC" --std-path="$ROOT" "$TMP/$f.lyx" --target=$t -o "$TMP/$f" >/dev/null 2>&1
    (exec timeout 30 "$emu" "$TMP/$f") >/dev/null 2>&1; rc=$?
    if [ $rc -eq 136 ]; then ok "$t: $f bricht mit SIGFPE ab"
    else no "$t: $f bricht mit SIGFPE ab" "rc=$rc, erwartet 136"; fi
  done
done
# arm-cm4: BNE +0 (D100) gefolgt von BKPT #0 (BE00).
hat_muster "arm-cm4: BNE gefolgt von BKPT"        "$TMP/d_arm-cm4" "00d100be"

# ===========================================================================
# IRO_CONST_STR — Zeichenketten (#1339, zweite Scheibe)
# ===========================================================================

# Ohne diesen Opcode scheiterte auf riscv und arm-cm4 schon `PrintLn("hallo")`.
# Ohne `import std.io`: PrintLn ist ein Builtin, und die IR-Strecke kennt
# StrLen aus der Unit nicht (eigene Luecke, hier nicht Gegenstand). Geprueft
# wird die ZEICHENKETTE, nicht die Bibliothek.
printf 'fn main(): int64 { PrintLn("hallo"); return 0; }\n' > "$TMP/str.lyx"
# esp32 seit #1786 mit dabei: dort liegen die Bytes inline im Codestrom und die
# Adresse entsteht PC-relativ ueber ein CALL0 auf eine Ruecksprungmarke —
# xtensa hat keinen Befehl, der den Programmzaehler liest.
#
# Bis 1.1.9N stand hier stattdessen die Gegenprobe, dass xtensa den Opcode LAUT
# ablehnt. Ein Test, dessen gruener Zustand eine fehlende Faehigkeit
# voraussetzt, verrottet mit dem naechsten Ausbau; der laute Default wird
# weiterhin in tests/ir_builtins_test.sh geprueft, dort an einer Luecke, die
# offen ist.
for t in arm64 riscv arm-cm4 esp32; do
  rm -f "$TMP/s_$t"
  if "$LYXC" --std-path="$ROOT" "$TMP/str.lyx" --target=$t -o "$TMP/s_$t" >/dev/null 2>&1; then
    ok "Zeichenkette uebersetzt fuer $t"
  else
    no "Zeichenkette uebersetzt fuer $t" "$("$LYXC" --std-path="$ROOT" "$TMP/str.lyx" --target=$t -o "$TMP/s_$t" 2>&1 | head -1)"
  fi
done

# Die Bytes stehen inline im Codestrom — und der Sprung muss sie GENAU
# ueberspringen. Das ist die eigentliche Fehlerquelle bei inline abgelegten
# Daten: eine um zwei Byte falsche Weite laesst den Prozessor in die
# Zeichenkette hineinlaufen, und das faellt bei keinem Uebersetzungslauf auf.
pruefe_sprung() { # name, datei, arch
  if python3 "$ROOT/tests/lib/pruefe_sprung.py" "$2" "$3"; then ok "$1"
  else no "$1" "Sprungweite passt nicht zur Zeichenkette"; fi
}
# riscv (#3519) und arm64 (#3611) legen Literale in den Datenbereich (kein
# Sprung mehr): gemessen wird die Ausgabe.
. "$(dirname "$0")/lib/qemu.sh"
if [ "$(timeout 30 "$QEMU_ARM64" "$TMP/s_arm64" 2>&1)" = hallo ]; then ok "arm64: Zeichenkette kommt unversehrt an"
else no "arm64: Zeichenkette kommt unversehrt an" "Ausgabe weicht ab oder qemu fehlt"; fi
if [ "$(timeout 30 "$QEMU_RISCV64" "$TMP/s_riscv" 2>&1)" = hallo ]; then ok "riscv: Zeichenkette kommt unversehrt an"
else no "riscv: Zeichenkette kommt unversehrt an" "Ausgabe weicht ab oder qemu fehlt"; fi
pruefe_sprung "arm-cm4: Sprung ueberspringt die Zeichenkette genau" "$TMP/s_arm-cm4" cm

# ===========================================================================
# Gegenproben
# ===========================================================================

# Ohne Division darf keine Zusicherung im Code stehen — sonst waere der
# Nachweis oben wertlos (das Muster koennte aus dem Rahmencode stammen).
printf 'fn main(): int64 { var a: int64 := 10; var b: int64 := 2; return a + b; }\n' > "$TMP/add.lyx"
rm -f "$TMP/a_arm64"
"$LYXC" --std-path="$ROOT" "$TMP/add.lyx" --target=arm64 -o "$TMP/a_arm64" >/dev/null 2>&1
if [ -f "$TMP/a_arm64" ]; then
  if od -An -tx1 "$TMP/a_arm64" | tr -d ' \n' | grep -q "3f0400b1"; then
    no "ohne Division keine Zusicherung im Code" "Pruefmuster auch ohne Division vorhanden"
  else
    ok "ohne Division keine Zusicherung im Code"
  fi
else
  no "ohne Division keine Zusicherung im Code" "uebersetzt nicht"
fi

# Der x86-Weg ist unberuehrt: er hat seine eigenen Pruefungen im Codegen und
# geht gar nicht ueber die IR-Strecke.
printf 'import std.io;\nfn main(): int64 { var a: int64 := 10; var b: int64 := 2; PrintLn(IntToStr(a / b)); return 0; }\n' > "$TMP/x86.lyx"
rm -f "$TMP/x86"
if "$LYXC" --std-path="$ROOT" "$TMP/x86.lyx" -o "$TMP/x86" >/dev/null 2>&1; then
  got="$("$TMP/x86" 2>&1)"
  if [ "$got" = "5" ]; then ok "x86-Division rechnet unveraendert richtig"
  else no "x86-Division rechnet unveraendert richtig" "'$got' erwartet '5'"; fi
else
  no "x86-Division rechnet unveraendert richtig" "uebersetzt nicht"
fi

# Und die Liste im Backend muss weiterhin zum Dispatcher passen — die Prüfung
# aus dem ersten Teil von #1339 gilt auch für die neuen Zweige.
for b in "src/backend/riscv_linux.lyx:rv" "src/backend/xtensa.lyx:xt" \
         "src/backend/arm_cm_backend.lyx:cm" "src/backend/arm64/emit_arm64.lyx:a64"; do
  datei="${b%%:*}"; praefix="${b##*:}"
  fehlend="$(python3 - "$ROOT/$datei" "$praefix" <<'PY'
import re,sys
s=open(sys.argv[1],encoding='utf-8').read(); pre=sys.argv[2]
i=s.index("fn %s_opBehandelt" % pre); j=s.index("return 0;", i)
liste=set(re.findall(r'op == ([A-Za-z0-9_]+)', s[i:j]))
k=s.index("fn emitInstr("); m=s.index("\n  fn ", k+10)
disp=set(re.findall(r'op == ([A-Za-z0-9_]+)', s[k:m]))
print(" ".join(sorted(disp - liste)))
PY
)"
  if [ -z "$fehlend" ]; then ok "$(basename "$datei"): Liste deckt den Dispatcher"
  else no "$(basename "$datei"): Liste deckt den Dispatcher" "nicht eingetragen: $fehlend"; fi
done

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
