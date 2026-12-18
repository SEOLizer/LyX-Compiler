#!/usr/bin/env bash
# tests/mcdc_ausstieg_3289_test.sh -- #3289 Punkt 2: --mcdc-laufzeit schreibt die .mcdc auch, wenn das
# Programm ueber sys_exit, sys_exit_group, panic, assert oder ein throw ohne Handler endet (vorher nur
# am Ende von main und ueber exit).
# Gemessen wird die WIRKUNG: dieselbe Entscheidung wird einmal ausgewertet, danach endet der Lauf auf
# je einem Weg. Die .mcdc muss auf JEDEM Weg byteweise gleich der des regulaeren Endes sein (gleiche
# Zeilen, gleiche CRC-32) und der Bericht muss sie annehmen. Gegenseite: ein Programm OHNE
# --mcdc-laufzeit schreibt auf keinem Weg eine Datei, und der Exit-Code bleibt der des Weges.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

cat > "$TMP/p.lyx" <<'LYX'
// Weg aus der Argumentzahl: 0 Rueckkehr, 1 sys_exit, 2 sys_exit_group, 3 panic, 4 assert, 5 throw, 6 exit
fn main(): int64 {
  var w: int64 := GetArgC() - 1;
  var a: int64 := 1;
  var b: int64 := 0;
  var r: int64 := 0;
  if (a != 0 && b != 0) { r := 1; } else { r := 2; }
  while (w == 1) { sys_exit(7); }
  while (w == 2) { sys_exit_group(7); }
  while (w == 3) { panic("p"c); }
  while (w == 4) { var n: int64 := 0; assert(n != 0); w := 0; }
  while (w == 5) { throw 5; }
  while (w == 6) { exit(7); }
  return 0;
}
LYX

"$LYXC" --std-path="$ROOT" --target=linux --mcdc-laufzeit "$TMP/p.lyx" -o "$TMP/p" >"$TMP/p.err" 2>&1 || { no uebersetzen "$(head -c 200 "$TMP/p.err")"; echo "PASS=$PASS FAIL=$FAIL"; exit 1; }
"$LYXC" --std-path="$ROOT" --target=linux "$TMP/p.lyx" -o "$TMP/q" >/dev/null 2>&1 || { no uebersetzen-ohne ""; exit 1; }

lauf() { local w=$1 args=() k=0; while [ "$k" -lt "$w" ]; do args+=(x); k=$((k+1)); done; "${@:2}" "${args[@]}" >/dev/null 2>&1; echo $?; }

rm -f "$TMP/p.mcdc"; rc0=$(lauf 0 "$TMP/p")
[ -s "$TMP/p.mcdc" ] && cp "$TMP/p.mcdc" "$TMP/soll.mcdc" || { no regulaeres-ende "keine Datei"; echo "PASS=$PASS FAIL=$FAIL"; exit 1; }
ok regulaeres-ende

namen=(x sys_exit sys_exit_group panic assert throw exit)
for w in 1 2 3 4 5 6; do
  rm -f "$TMP/p.mcdc" "$TMP/q.mcdc"
  rc=$(lauf $w "$TMP/p")
  if [ ! -s "$TMP/p.mcdc" ]; then no "${namen[$w]}" "keine .mcdc"; continue; fi
  if ! cmp -s "$TMP/p.mcdc" "$TMP/soll.mcdc"; then no "${namen[$w]}" ".mcdc weicht vom regulaeren Ende ab"; continue; fi
  "$LYXC" --mcdc-bericht="$TMP/b.txt" "$TMP/p.mcdc" >/dev/null 2>&1 || { no "${namen[$w]}" "Bericht lehnt ab"; continue; }
  rcq=$(lauf $w "$TMP/q")
  if [ -e "$TMP/q.mcdc" ]; then no "${namen[$w]}-ohne-flag" "Datei ohne --mcdc-laufzeit"; continue; fi
  if [ "$rc" = "$rcq" ]; then ok "${namen[$w]}"; else no "${namen[$w]}" "Exit mit Dump=$rc ohne=$rcq"; fi
done
echo "PASS=$PASS FAIL=$FAIL"; [ "$FAIL" -eq 0 ]
