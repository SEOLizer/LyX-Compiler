#!/usr/bin/env bash
# tests/parallel_for_3146_test.sh — #3146: `parallel for` auf std.rt.
#
# Gemessen: bitgleich zur seriellen Schleife (Modulfeld, Local-Feld, atomare
# Summe, leerer Bereich). Gegenseite: was still verloren ginge oder den Rumpf
# verlaesst, weist die Uebersetzung ab. arm64/riscv64: std.rt startet dort
# nicht — Abbruch mit Meldung.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/qemu.sh"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

: parallel.gueltig
cat > "$TMP/p.lyx" <<'LYX'
import std.rt.muster;
var g_sum: int64;
var g_a: int64[10000];
var g_b: int64[10000];
fn main(): int64 {
  var off := 3;
  var lok: [100]int64;
  parallel for i := 0 to 9999 do { g_a[i] := i * i + off; atomic_fetch_add(@g_sum, i); }
  var j: int64 := 0;
  while (j < 10000) { g_b[j] := j * j + off; j := j + 1; }
  parallel for i := 0 to 99 do { var t := i + off; lok[i] := t; }
  var falsch: int64 := 0;
  j := 0; while (j < 10000) { if (g_a[j] != g_b[j]) { falsch := falsch + 1; } j := j + 1; }
  j := 0; while (j < 100) { if (lok[j] != j + off) { falsch := falsch + 1; } j := j + 1; }
  PrintInt(falsch); PrintStr(" "); PrintInt(g_sum); PrintStr(" ");
  parallel for i := 5 to 4 do { atomic_fetch_add(@g_sum, 1); }
  parallel for i := 7 to 7 do { atomic_fetch_add(@g_sum, i); }
  PrintInt(g_sum);
  return 0;
}
LYX
if ! (cd "$TMP" && "$LYXC" p.lyx --std-path="$ROOT" -o p > p.log 2>&1); then fail "x86_64 uebersetzt nicht: $(grep -m3 -i error "$TMP/p.log")"
else
  ist="$(timeout 60 "$TMP/p")"; rc=$?
  [ $rc = 0 ] && [ "$ist" = "0 49995000 49995007" ] || fail "x86_64 rc=$rc '$ist'"
fi
for ziel in arm64 riscv64; do
  q="${QEMU_ARM64:-qemu-fehlt}"; [ $ziel = riscv64 ] && q="${QEMU_RISCV64:-qemu-fehlt}"
  command -v "$q" >/dev/null || { echo "SKIP: $q fehlt"; continue; }
  (cd "$TMP" && "$LYXC" p.lyx --std-path="$ROOT" --target=$ziel -o p_$ziel > p_$ziel.log 2>&1) || { fail "$ziel uebersetzt nicht"; continue; }
  ist="$(timeout 60 "$q" "$TMP/p_$ziel" 2>&1)"; rc=$?
  # Entweder richtig gerechnet oder laut abgebrochen — nie still nichts.
  { [ $rc = 0 ] && [ "$ist" = "0 49995000 49995007" ]; } || { [ $rc = 1 ] && case "$ist" in *"nicht startbar"*) true;; *) false;; esac; } || fail "$ziel rc=$rc '$ist'"
done

: parallel.ungueltig
weise_ab() { # name, Meldung, Rumpf von main
  printf 'import std.rt.muster;\nfn main(): int64 { var k: int64 := 0; var d: array<int64> := []; %s return 0; }\n' "$3" > "$TMP/n.lyx"
  if (cd "$TMP" && "$LYXC" n.lyx --std-path="$ROOT" -o n >n.log 2>&1); then fail "$1: angenommen"
  elif ! grep -q "$2" "$TMP/n.log" || ! grep -q "line 2" "$TMP/n.log"; then fail "$1: andere Meldung: $(head -3 "$TMP/n.log")"; fi
}
weise_ab ":=" "ginge verloren" 'parallel for i := 0 to 3 do { k := k + i; }'
weise_ab "+=" "ginge verloren" 'parallel for i := 0 to 3 do { k += 1; }'
weise_ab "++" "ginge verloren" 'parallel for i := 0 to 3 do { k++; }'
weise_ab "@" "ginge verloren" 'parallel for i := 0 to 3 do { atomic_fetch_add(@k, 1); }'
weise_ab "push" "ginge verloren" 'parallel for i := 0 to 3 do { push(d, i); }'
weise_ab "Methode push" "ginge verloren" 'parallel for i := 0 to 3 do { d.push(i); }'
weise_ab "return" "verlaesst den Rumpf" 'parallel for i := 0 to 3 do { return 1; }'
weise_ab "break" "verlaesst den Rumpf" 'parallel for i := 0 to 3 do { break; }'
weise_ab "downto" "#3146" 'parallel for i := 3 downto 0 do { }'
weise_ab "step" "#3146" 'parallel for i := 0 to 8 step 2 do { }'

: parallel.grenz
# break in einer INNEREN Schleife gehoert dieser und bleibt erlaubt.
printf 'import std.rt.muster;\nvar g: int64;\nfn main(): int64 { parallel for i := 0 to 9 do { var j := 0; while (j < 5) { j := j + 1; if (j == 2) { break; } } atomic_fetch_add(@g, j); } PrintInt(g); return 0; }\n' > "$TMP/w.lyx"
(cd "$TMP" && "$LYXC" w.lyx --std-path="$ROOT" -o w >w.log 2>&1) && [ "$("$TMP/w")" = 20 ] || fail "break in innerer Schleife"
printf 'fn main(): int64 { parallel for i := 0 to 3 do { } return 0; }\n' > "$TMP/i.lyx"
(cd "$TMP" && "$LYXC" i.lyx --std-path="$ROOT" -o i >i.log 2>&1) && fail "ohne import angenommen"
grep -q "RtParallelForCl" "$TMP/i.log" || fail "ohne import: keine Meldung"

[ $FAIL = 0 ] && echo "PASS: parallel for (#3146)"
exit $FAIL
