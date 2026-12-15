#!/usr/bin/env bash
# tests/xtensa_adressen_test.sh — Adressen von Locals und Globals auf xtensa (#3157).
#
# IRO_LOAD_LOCAL_ADDR (63, `@x` auf ein Local) und IRO_LOAD_GLOBAL_ADDR (66, `@g`
# auf eine Modulvariable) waren auf xtensa nicht umgesetzt; der Emitter brach
# dort laut ab. Ohne diese beiden Adressen lassen sich schmale Speicherzugriffe
# (peek8/poke8/peek16/poke16) aus Lyx nicht messen, weil die Zeiger fehlen.
#
# Gemessen wird der WERT, nicht das Vorhandensein: der Zeiger aus `@x` zeigt auf
# den Slot des Locals, der Zeiger aus `@g` auf das Datenwort der Modulvariable.
# Ausgefuehrt unter qemu-xtensa ueber tests/lib/xtensa_huelle.py.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

ulimit -c 0
PASS=0; FAIL=0

. "$(dirname "$0")/lib/qemu.sh"   # #2048: beide Paketnamen
QEMU="$QEMU_XTENSA"
HUELLE="$ROOT/tests/lib/xtensa_huelle.py"
if [ -z "$QEMU" ]; then
  echo "HINWEIS: qemu-xtensa-static fehlt — es wird nur uebersetzt, nicht ausgefuehrt."
fi

run() { # name, quelltext, erwarteter exit-code
  printf "%s" "$2" > "$TMP/c.lyx"
  if ! (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" --target=esp32 -o "$TMP/c.elf" >"$TMP/c.log" 2>&1); then
    echo "FAIL $1: uebersetzt nicht: $(grep -m1 -iE 'error|Builtin-ID|Opcode' "$TMP/c.log")"
    FAIL=$((FAIL+1)); return
  fi
  if [ -z "$QEMU" ]; then echo "PASS $1 (nur uebersetzt)"; PASS=$((PASS+1)); return; fi
  if ! python3 "$HUELLE" "$TMP/c.elf" "$TMP/c.run" >/dev/null 2>&1; then
    echo "FAIL $1: Huelle konnte das Abbild nicht umpacken"
    FAIL=$((FAIL+1)); return
  fi
  timeout 60 "$QEMU" "$TMP/c.run" >/dev/null 2>&1; local rc=$?
  if [ "$rc" -eq "$3" ]; then echo "PASS $1 (=$rc)"; PASS=$((PASS+1))
  else echo "FAIL $1: exit=$rc erwartet $3"; FAIL=$((FAIL+1)); fi
}

# --- IRO_LOAD_LOCAL_ADDR (63): `@x` zeigt auf den Slot des Locals ----------
# Schreiben ueber den Zeiger, Lesen ueber den Namen: die Adresse ist die echte.
run "local_adresse_schreiben" 'fn main(): int64 { var x: int64 := 0; var p: int64 := @x; poke8(p, 42); return x; }' 42
# Lesen ueber den Zeiger nach Schreiben ueber den Namen.
run "local_adresse_lesen"     'fn main(): int64 { var x: int64 := 42; var p: int64 := @x; return peek8(p); }' 42

# --- IRO_LOAD_GLOBAL_ADDR (66): `@g` zeigt auf das Datenwort der Modulvariable
run "global_adresse_schreiben" 'var g: int64 := 0; fn main(): int64 { var p: int64 := @g; poke8(p, 42); return g; }' 42
run "global_adresse_lesen"     'var g: int64 := 42; fn main(): int64 { var p: int64 := @g; return peek8(p); }' 42

# Laut statt still: `@g` auf ein Global, dessen Anfangswert nicht in ein Wort
# passt (Merker, #2239), wird abgewiesen — ein Schreibzugriff ueber den Zeiger
# setzte den Merker nicht, das Programm braeche spaeter falsch mit ILL ab.
printf '%s' 'var g: int64 := 5000000000; fn main(): int64 { var p: int64 := @g; return 0; }' > "$TMP/m.lyx"
if (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" "$TMP/m.lyx" --target=esp32 -o "$TMP/m.elf" >"$TMP/m.log" 2>&1); then
  echo "FAIL global_merker_laut: @g auf 64-Bit-Global wurde still uebersetzt"; FAIL=$((FAIL+1))
elif grep -q "#3157" "$TMP/m.log"; then
  echo "PASS global_merker_laut"; PASS=$((PASS+1))
else
  echo "FAIL global_merker_laut: Abbruch ohne Verweis auf #3157: $(head -1 "$TMP/m.log")"; FAIL=$((FAIL+1))
fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
