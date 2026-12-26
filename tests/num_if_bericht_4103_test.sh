#!/usr/bin/env bash
# tests/num_if_bericht_4103_test.sh — #4103: num-Funktion im @if-Block (Wurzel und
# Unit, auch geschachtelt und adaptiv) rechnet; --numeric-report auch bei Ablehnung,
# ohne Schranke und Messwert.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"   # QEMU_ARM64, QEMU_RISCV64 (#2048)
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
bau() { (cd "$TMP" && timeout 120 "$LYXC" "$1" --std-path="$ROOT" -I "$TMP" -o "$2" "${@:3}") > "$TMP/log" 2>&1; }
# lauf <name> <datei> [flags..]: Exit 7 = alle Werte stimmen.
lauf() { rm -f "$TMP/p"; if bau "$2" p "${@:3}"; then "$TMP/p"; rc=$?; [ $rc -eq 7 ] && ok "$1" || no "$1" "rc=$rc"; else no "$1" "$(grep -m3 -i error "$TMP/log")"; fi; }

# fnq <name> <profil>
fnq() { printf '%s\n' '@accuracy(abs: 0.000001)' "@numeric($2)" \
  "pub fn $1(raw: R): f64 { var x: num := raw as num; return (x / 10) as f64; }"; }
P53='mode: precision, bits: 53'
AD='mode: adaptive, bits: 24, max_bits: 53'
T='pub type R = int64 range -1000..1000;'
M='fn main(): int64 { if (d(10) == 1.0 && d(-1000) == -100.0) { return 7; } return 0; }'

{ echo '@if(1 == 1) {'; echo "$T"; fnq d "$P53"; echo '}'; echo "$M"; } > "$TMP/w.lyx"
lauf "Wurzel: num im @if" w.lyx
for p in "$P53" "$AD"; do
  { echo 'unit ua;'; echo '@if(1 == 1) {'; echo "$T"; echo '@if(2 > 1) {'; fnq d "$p"; echo '}'; echo '}'; } > "$TMP/ua.lyx"
  printf 'import ua;\n%s\n' "$M" > "$TMP/u.lyx"
  lauf "Unit: num im geschachtelten @if ($p)" u.lyx
done
{ echo "$T"; echo '@if(1 == 2) {'; fnq e "$P53"; echo '} @else {'; fnq d "$AD"; echo '}'; echo "$M"; } > "$TMP/el.lyx"
lauf "Wurzel: adaptiv im @else" el.lyx
for z in "arm64 ${QEMU_ARM64:-}" "riscv ${QEMU_RISCV64:-}"; do
  set -- $z; [ -n "${2:-}" ] || { echo "SKIP $1"; continue; }
  if bau w.lyx p --target=$1; then $2 "$TMP/p"; [ $? -eq 7 ] && ok "$1: num im @if" || no "$1" "Wert"; else no "$1" "$(grep -m3 -i error "$TMP/log")"; fi
done

# Bericht bei Ablehnung: <name> <code> <quelle>
abw() { printf '%s\n' "$3" > "$TMP/a.lyx"
  if bau a.lyx p --numeric-report; then no "$1" "nicht abgewiesen"; return; fi
  grep -q '^== numeric-report: d ' "$TMP/log" && grep -qx "Ergebnis: abgewiesen $2" "$TMP/log" \
    && ! grep -qE 'Bewiesene Schranke|Messwert' "$TMP/log" && ok "$1" || no "$1" "$(tail -6 "$TMP/log")"; }
X='fn d(raw: R): f64 { var x: num := raw as num; return (x / 10) as f64; }'
Z='fn main(): int64 { return 0; }'
A='@accuracy(abs: 0.000001)'
abw "Bericht NUM003" NUM003 "$T
$A
@numeric(mode: precision, bits: 24)
$X
$Z"
grep -q '^Bereich: raw in -1000..1000' "$TMP/log" && grep -q '^Toleranz: abs 1.000e-6' "$TMP/log" && ok "Bericht nennt Bereich und Toleranz" || no "Bericht Felder" "$(tail -6 "$TMP/log")"
abw "Bericht NUM006" NUM006 "$T
$A
@numeric($P53)
fn d(raw: R): f64 { var x: num := h(); return x as f64; }
$Z"
abw "Bericht NUM004" NUM004 "$T
@numeric($P53)
$X
$Z"
abw "Bericht NUM001 (Parser)" NUM001 "$T
$A
$X
$Z"
abw "Bericht NUM005 (Attribut, Parser)" NUM005 "$T
@critical
$A
@numeric($P53)
$X
$Z"

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
