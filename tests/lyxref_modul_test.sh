#!/usr/bin/env bash
# tests/lyxref_modul_test.sh — Referenzinterpreter Stufe 2, Schritt 2 (#3469): Units.
# Jedes Programm tests/lyxref/modul/modul_*.lyx importiert Units aus demselben Verzeichnis. Der Interpreter
# fuehrt mehrere Syntaxbaeume (ein Knoten ist Unit << 32 | Index); die Ausgabe muss auf x86-64 (-O0, -O2),
# arm64 und riscv64 (unter qemu) bytegleich sein. Die Programme messen den WEG: Zustand von Modulvariablen
# ueber Unit-Grenzen, gleichnamige nicht-oeffentliche Funktionen und Variablen zweier Units, verschachtelte
# und rautenfoermige Importe, Structs und Konstanten aus Units.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
. "$ROOT/tests/lib/lyxref.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

[ -n "$QEMU_ARM64" ] && [ -n "$QEMU_RISCV64" ] || { echo "FAIL qemu: arm64 und riscv64 werden gebraucht"; exit 1; }
lyxref_bauen "$TMP/ref" || exit 1
D="$ROOT/tests/lyxref/modul"

for src in "$D"/modul_*.lyx; do
  n="$(basename "$src" .lyx)"
  (cd "$TMP" && ulimit -c 0 && ulimit -v 4000000 && exec timeout 60 "$TMP/ref" --std-path="$ROOT" "$src" </dev/null >"$TMP/soll.out" 2>"$TMP/soll.err"); srcrc=$?
  if grep -q '^lyxref: ' "$TMP/soll.err"; then no "$n: Interpreter hat kein Urteil: $(head -c 200 "$TMP/soll.err")"; continue; fi
  [ -s "$TMP/soll.out" ] || { no "$n: Interpreter gibt nichts aus"; continue; }
  for z in x86 arm64 riscv; do
    tflag=""; emu=""
    [ $z = arm64 ] && { tflag=--target=arm64; emu="$QEMU_ARM64"; }
    [ $z = riscv ] && { tflag=--target=riscv; emu="$QEMU_RISCV64"; }
    for o in -O0 -O2; do
      if ! (cd "$ROOT" && "$LYXC" --std-path="$ROOT" -I "$D" $tflag $o "$src" -o "$TMP/c.bin") >"$TMP/c.log" 2>&1; then
        no "$n $z$o: uebersetzt nicht: $(grep -a -m1 -i error "$TMP/c.log")"; continue
      fi
      (cd "$TMP" && ulimit -c 0 && ulimit -v 4000000 && ulimit -f 20000 && exec timeout 60 $emu "$TMP/c.bin" </dev/null >"$TMP/c.out" 2>"$TMP/c.err"); crc=$?
      if [ $crc = $srcrc ] && cmp -s "$TMP/c.out" "$TMP/soll.out" && cmp -s "$TMP/c.err" "$TMP/soll.err"; then ok "$n $z$o"
      else no "$n $z$o: rc $crc (Interpreter $srcrc), $(cmp "$TMP/c.out" "$TMP/soll.out" 2>&1 | head -c 150)"; fi
    done
  done
done

# fall NAME SOLL-STDOUT: Sollwerte von Hand gerechnet, nicht aus dem Compiler (modul_haupt.lyx)
(cd "$TMP" && "$TMP/ref" --std-path="$ROOT" "$D/modul_haupt.lyx" </dev/null >"$TMP/h.out" 2>&1)
if [ "$(tr '\n' ' ' < "$TMP/h.out")" = "101 102 1103 1207 104 17 19 3628800 42 5 18 1 " ]; then ok "modul_haupt: Sollwerte von Hand"; else no "modul_haupt: $(tr '\n' ' ' < "$TMP/h.out")"; fi
(cd "$TMP" && "$TMP/ref" --std-path="$ROOT" "$D/modul_namen.lyx" </dev/null >"$TMP/h.out" 2>&1)
if [ "$(tr '\n' ' ' < "$TMP/h.out")" = "111 221 112 222 " ]; then ok "modul_namen: Sollwerte von Hand"; else no "modul_namen: $(tr '\n' ' ' < "$TMP/h.out")"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
