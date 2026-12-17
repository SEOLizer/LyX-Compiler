#!/usr/bin/env bash
# tests/struct_entscheidung_3433_test.sh — #3433 Punkt 1 und 4 (Entscheidungen).
#
#   Punkt 1: `[N][M]S` bleibt auf den IR-Zielen (arm64, riscv64) eine LAUTE Abweisung
#            (#3383): der Uebersetzer bricht mit Meldung ab und schreibt kein Programm.
#            x86-64 kann es und liefert den Wert. Gemessen wird beides.
#   Punkt 4: `sizeof(T)` fuer einen Struct MIT Methode. x86-64 legt das Klassenlayout
#            an (VMT-Zeiger auf Offset 0, #3219) und meldet 16; die IR-Ziele legen kein
#            VMT-Feld an und melden 8. Das ist je Ziel das tatsaechliche Layout -- kein
#            Fehler, der sich angleichen laesst, ohne das Layout zu aendern. Gemessen
#            wird der zur Laufzeit gelesene Wert je Ziel.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"   # #2048
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0 2>/dev/null
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

emu() { case $1 in arm64) echo "$QEMU_ARM64";; riscv64) echo "$QEMU_RISCV64";; *) echo "";; esac; }

# --- Punkt 4: sizeof mit Methode -------------------------------------------
cat > "$TMP/sz.lyx" <<'LYX'
import std.io;
type Inner = struct { wert: int64; fn get(): int64 { return self.wert; } };
type Plain = struct { wert: int64; };
fn main(): int64 {
  PrintLn(IntToStr(sizeof(Inner)));
  PrintLn(IntToStr(sizeof(Plain)));
  return 0;
}
LYX
for t in x86_64 arm64 riscv64; do
  run="$(emu $t)"
  if [ "$t" != x86_64 ] && [ -z "$run" ]; then echo "SKIP sizeof $t: kein Emulator"; continue; fi
  if ! "$LYXC" --target=$t --std-path="$ROOT" "$TMP/sz.lyx" -o "$TMP/sz_$t" >"$TMP/sz_$t.log" 2>&1; then
    no "sizeof $t: uebersetzt" "$(grep -iE 'error|lyxc:' "$TMP/sz_$t.log" | head -1)"; continue
  fi
  got="$( ( cd "$TMP"; if [ -n "$run" ]; then timeout 60 $run "$TMP/sz_$t"; else timeout 60 "$TMP/sz_$t"; fi ) 2>&1 | tr '\n' ' ')"
  want="8 8 "; [ "$t" = x86_64 ] && want="16 8 "
  if [ "$got" = "$want" ]; then ok "sizeof(Inner mit Methode) $t = ${want%% *}, Plain 8"; else no "sizeof $t" "'$got' erwartet '$want'"; fi
done

# --- Punkt 1: [N][M]S ------------------------------------------------------
cat > "$TMP/mdim.lyx" <<'LYX'
import std.io;
type S = struct { a: int64; b: int64; };
fn main(): int64 {
  var g: [2][3]S;
  g[1][2].a := 7;
  PrintLn(IntToStr(g[1][2].a));
  return 0;
}
LYX
for t in arm64 riscv64; do
  rm -f "$TMP/md_$t"
  "$LYXC" --target=$t --std-path="$ROOT" "$TMP/mdim.lyx" -o "$TMP/md_$t" >"$TMP/md_$t.log" 2>&1; rc=$?
  if [ "$rc" != 0 ] && [ ! -e "$TMP/md_$t" ] && grep -q "#3383" "$TMP/md_$t.log"; then
    ok "[N][M]S auf $t: laute Abweisung (#3383), kein Programm"
  else no "[N][M]S auf $t" "rc $rc, Programm entstanden oder keine Meldung (#3383)"; fi
done
if "$LYXC" --target=x86_64 --std-path="$ROOT" "$TMP/mdim.lyx" -o "$TMP/md_x" >"$TMP/md_x.log" 2>&1 && [ "$("$TMP/md_x" 2>&1)" = 7 ]; then
  ok "[N][M]S auf x86_64: Wert 7"
else no "[N][M]S auf x86_64" "Uebersetzung oder Wert falsch"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
