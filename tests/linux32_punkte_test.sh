#!/usr/bin/env bash
# tests/linux32_punkte_test.sh — #2555: Querschnittspunkte fuer 32-Bit-Linux (Ziele 15, 16).
#
# Jeder Punkt misst einen Wert oder eine Meldung am Erzeugnis, und jeweils mit dem
# x86-64-Gegenstueck: Zielmodell (.lyu-Kennung, Wortbreite, ELF-Klasse, Syscallraum,
# Name), Zielkonstanten (TARGET_ARCH, TARGET_CPU_MASKE, TARGET_HAS_CRC), FFI-Abweisung,
# Abweisung nicht umgesetzter Builtins, ausdruecklicher LCBS-Hinweis.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }
QEMU_ARM="$(command -v qemu-arm || true)"

# 1. Zielmodell, host-uebersetzt: Werte aus src/backend/ziel_modell.lyx und lyu_reader.lyx.
cat > "$TMP/modell.lyx" <<'LYX'
import src.std.alloc;
import src.std.io;
import src.backend.ziel_modell;
import src.lyu_reader;
fn main(): int64 {
  var v1: int64 := ZielLyuArch(1);
  var v15: int64 := ZielLyuArch(15);
  var v16: int64 := ZielLyuArch(16);
  var r3: int64 := ZielLyuArch(3);
  PrintLn(v1);
  PrintLn(v15);
  PrintLn(v16);
  PrintLn(r3);
  PrintStrLn(LyuArchName(v16));
  PrintLn(ZielWortBytes(1));
  PrintLn(ZielWortBytes(15));
  PrintLn(ZielWortBytes(16));
  PrintLn(ZielElfKlasse(1));
  PrintLn(ZielElfKlasse(15));
  PrintLn(ZielElfKlasse(16));
  PrintLn(ZielSyscallRaum(1));
  PrintLn(ZielSyscallRaum(15));
  PrintLn(ZielSyscallRaum(16));
  PrintLn(ZielSchreibtDateiSelbst(15));
  PrintLn(ZielSchreibtDateiSelbst(16));
  PrintStrLn(ZielName(15));
  PrintStrLn(ZielName(16));
  return 0;
}
LYX
( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$TMP/modell.lyx" -o "$TMP/modell" ) >"$TMP/modell.log" 2>&1 \
  || { nok "Zielmodell uebersetzt nicht: $(head -2 "$TMP/modell.log")"; }
if [ -x "$TMP/modell" ]; then
  "$TMP/modell" >"$TMP/modell.out" 2>&1
  soll='0
10
10
4
ilp32
8
4
4
2
1
1
1
7
6
1
1
linux-arm32
linux-i386'
  if [ "$(cat "$TMP/modell.out")" = "$soll" ]; then
    ok "Zielmodell: .lyu-Kennung 10 (ILP32) fuer 15 und 16, x86-64 unveraendert (0), Wortbreite 4, ELF32, Syscallraeume 7/6, Namen"
  else
    nok "Zielmodell: Abweichung"; diff <(echo "$soll") "$TMP/modell.out" | head -8
  fi
fi

# 2. Zielkonstanten je Ziel (kompiliert und gelaufen). x86-64 ist die Gegenprobe.
zielwerte() {  # $1 = --target, $2 = Lauf-Befehl (leer = nativ)
  printf 'fn main(): int64 {\n  var a: int64 := TARGET_ARCH;\n  var m: int64 := TARGET_CPU_MASKE;\n  var c: int64 := TARGET_HAS_CRC;\n  PrintLn(a);\n  PrintLn(m);\n  PrintLn(c);\n  return 0;\n}\n' > "$TMP/konst.lyx"
  ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" --target="$1" "$TMP/konst.lyx" -o "$TMP/konst.$1" ) >"$TMP/konst.log" 2>&1 || return 1
  if [ -n "$2" ]; then timeout 60 "$2" "$TMP/konst.$1"; else timeout 60 "$TMP/konst.$1"; fi
}
for paar in "linux:1 1 0:" "linux-i386:7 1 0:" "linux-arm32:8 1 0:"; do
  tg="${paar%%:*}"; rest="${paar#*:}"; soll="${rest%%:*}"
  run=""; [ "$tg" = "linux-arm32" ] && run="$QEMU_ARM"
  if [ "$tg" = "linux-arm32" ] && [ -z "$run" ]; then nok "$tg: qemu-arm fehlt"; continue; fi
  ist="$(zielwerte "$tg" "$run" | tr '\n' ' ' | sed 's/ $//')"
  if [ "$ist" = "$soll" ]; then ok "$tg: TARGET_ARCH TARGET_CPU_MASKE TARGET_HAS_CRC = $soll (Zusage: nur Grundausstattung, kein Vektor)"
  else nok "$tg: Zielkonstanten $ist, erwartet $soll"; fi
done

# 3. FFI: extern fn mit grant. x86-64 uebersetzt; 15 und 16 weisen laut mit Grund ab.
cat > "$TMP/ffi.lyx" <<'LYX'
@capabilities([system.time])
extern fn getpid(): int64 link "libc.so.6" grant system.time;
fn main(): int64 {
  var p: int64 := getpid();
  return p - p;
}
LYX
for tg in linux linux-i386 linux-arm32; do
  ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" --target="$tg" "$TMP/ffi.lyx" -o "$TMP/ffi.$tg" ) >"$TMP/ffi.$tg.log" 2>&1; rc=$?
  if [ "$tg" = "linux" ]; then
    [ "$rc" -eq 0 ] && ok "FFI x86-64: extern fn mit grant uebersetzt (Gegenprobe)" || nok "FFI x86-64: rc $rc"
  else
    if [ "$rc" -ne 0 ] && grep -q "FFI-Aufruf (extern fn) ist auf diesem Ziel nicht umgesetzt (#2170)" "$TMP/ffi.$tg.log"; then
      ok "FFI $tg: laut abgewiesen mit Zielnamen und Issue"
    else nok "FFI $tg: rc $rc, Meldung $(grep -m1 'error' "$TMP/ffi.$tg.log")"; fi
  fi
done

# 4. Nicht umgesetztes Builtin (PrintFloat, Id 9): auf x86-64 da, auf 15 und 16 laut abgewiesen.
# (Bis 1.3.11D stand hier Random, Id 4 -- seit #3888 senkt der Lowerer es, die Luecke war zu.)
printf 'fn main(): int64 {\n  PrintFloat(1.5);\n  return 0;\n}\n' > "$TMP/bi.lyx"
for tg in linux linux-i386 linux-arm32; do
  ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" --target="$tg" "$TMP/bi.lyx" -o "$TMP/bi.$tg" ) >"$TMP/bi.$tg.log" 2>&1; rc=$?
  if [ "$tg" = "linux" ]; then
    [ "$rc" -eq 0 ] && ok "Builtin x86-64: PrintFloat uebersetzt (Gegenprobe)" || nok "Builtin x86-64: rc $rc"
  else
    if [ "$rc" -ne 0 ] && grep -q "Builtin 9 ist fuer dieses Ziel noch nicht umgesetzt" "$TMP/bi.$tg.log"; then
      ok "Builtin $tg: PrintFloat (9) laut abgewiesen"
    else nok "Builtin $tg: rc $rc"; fi
  fi
done

# 5. LCBS: x86-64 bewertet die Merkmale, 15 und 16 sagen ausdruecklich, dass sie es nicht tun.
printf 'fn main(): int64 {\n  return 0;\n}\n' > "$TMP/lcbs.lyx"
( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$TMP/lcbs.lyx" -o "$TMP/lcbs.x" ) >"$TMP/lcbs.x.log" 2>&1
grep -q "Stack Canaries" "$TMP/lcbs.x.log" && ok "LCBS x86-64: Audit bewertet Stack-Canaries (Gegenprobe)" || nok "LCBS x86-64: kein Audit-Befund"
for tg in linux-i386 linux-arm32; do
  ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" --target="$tg" "$TMP/lcbs.lyx" -o "$TMP/lcbs.$tg" ) >"$TMP/lcbs.$tg.log" 2>&1; rc=$?
  if [ "$rc" -eq 0 ] && grep -q "LCBS-Audit fuer $tg nicht ausgefuehrt" "$TMP/lcbs.$tg.log" && ! grep -q "Stack Canaries" "$TMP/lcbs.$tg.log"; then
    ok "LCBS $tg: Hinweis statt stillem Schweigen, kein Canary-Anspruch"
  else nok "LCBS $tg: rc $rc"; fi
done

echo "---"
echo "$PASS PASS / $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
