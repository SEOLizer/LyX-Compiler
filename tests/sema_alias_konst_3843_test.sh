#!/usr/bin/env bash
# tests/sema_alias_konst_3843_test.sh -- #3843: `k::K` / `k.K` unter `import m as k;`
# fuer con, Modulvariable (lesen und schreiben), Enum und Arraygroesse -- auf x86-64,
# arm64 und riscv64 (qemu, gemeinsamer IR-Weg). Gegenseite: ein nicht-pub-Name
# bleibt unerreichbar, ein unbekanntes Mitglied wird abgewiesen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$ROOT/tests/lib/qemu.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
cat > "$T/m3843.lyx" <<'E'
unit m3843;
pub con K: int64 := 7;
pub con N: int64 := 3;
con PRIV: int64 := 9;
pub var gv: int64 := 3;
pub enum E { P, Q, R }
E
cat > "$T/ok.lyx" <<'E'
import m3843 as k;
fn main(): int64 {
  var arr: int64[k::N];
  arr[2] := k::K;
  k::gv := k::gv + 10;
  var e: k.E := k.E.R;
  var r: int64 := 0;
  if (e == k.E.R) { r := 100; } else { r := 1; }
  return arr[2] + k::gv + r + k::K - 7 - 13 - 100 + 42;
}
E
for z in x86 arm64 riscv64; do
  case $z in x86) fl=""; lauf="" ;; arm64) fl=--target=arm64; lauf="$QEMU_ARM64" ;; riscv64) fl=--target=riscv64; lauf="$QEMU_RISCV64" ;; esac
  [ $z = x86 ] || [ -n "$lauf" ] || { echo "FAIL $z: qemu fehlt -- NICHT gemessen"; FAIL=$((FAIL+1)); continue; }
  if (cd "$T" && "$LYXC" $fl --std-path="$ROOT" -I . ok.lyx -o ok.$z) >"$T/ok.$z.log" 2>&1; then
    (cd "$T" && $lauf ./ok.$z >/dev/null 2>&1); rc=$?
    [ "$rc" = 49 ] && ok "$z: con, var, Enum, Arraygroesse ueber den Alias" || nok "$z: rc=$rc (erwartet 49)"
  else nok "$z: uebersetzt nicht: $(grep -m1 error "$T/ok.$z.log")"; fi
done
lehnt() { printf 'import m3843 as k;\nfn main(): int64 { %s }\n' "$2" > "$T/$1.lyx"
  if (cd "$T" && "$LYXC" --std-path="$ROOT" -I . $1.lyx -o $1.bin) >"$T/$1.log" 2>&1; then nok "$1: angenommen"
  elif grep -q "${3:-error}" "$T/$1.log"; then ok "$1: abgewiesen"; else nok "$1: falsche Meldung"; fi; }
lehnt privat 'return k::PRIV;' 'nicht pub'
lehnt unbekannt 'return k::GIBTSNICHT;'
lehnt ohne_alias 'return m3843::K;'
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
