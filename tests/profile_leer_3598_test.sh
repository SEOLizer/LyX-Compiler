#!/usr/bin/env bash
# tests/profile_leer_3598_test.sh — #3598 (b): --profile bei leerer Registry.
#
# Ohne --profile ist die Registry der Laufzeitmessung leer. Dann gibt
# profile_report() NICHTS aus -- byte-genau leer, auf x86-64 wie auf arm64.
# Die andere Seite: mit --profile ist die Registry gefuellt, und das Programm
# druckt den Bericht je Funktion ("[PROFILE] main: ..."). Geprueft wird die
# Ausgabe, nicht der Zeitwert (x86-64 Takte, arm64 ns).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if [ -z "$QEMU_ARM64" ]; then echo "FAIL qemu fuer arm64 fehlt — NICHT gemessen"; exit 1; fi

cat > "$TMP/p.lyx" <<'LYX'
unit main;
fn work(n: int64): int64 { return n + 1; }
fn main(): int64 { var x: int64 := work(1); profile_report(); return 0; }
LYX

# lauf ziel kennzeichen -> Ausgabe nach $TMP/aus.$ziel.$kz
lauf() {
  local ziel=$1 kz=$2 tg="" emu=""
  [ "$ziel" = arm64 ] && { tg="--target=arm64"; emu="$QEMU_ARM64 -L /usr/aarch64-linux-gnu"; }
  local fl=""; [ -n "$kz" ] && fl="--profile"
  "$LYXC" $tg $fl --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/bin.$ziel.$kz" >"$TMP/log.$ziel.$kz" 2>&1 ||
    { echo "compile $ziel $kz rc!=0"; return 1; }
  (ulimit -c 0; $emu "$TMP/bin.$ziel.$kz" >"$TMP/aus.$ziel.$kz" 2>&1)
}

for ziel in x86-64 arm64; do
  if [ "$ziel" = x86-64 ]; then z=x86; else z=arm64; fi
  # Seite 1: leere Registry -> byte-genau leer
  if lauf "$z" "" && [ ! -s "$TMP/aus.$z." ]; then ok "$ziel ohne --profile: profile_report druckt nichts"
  else nok "$ziel ohne --profile: Ausgabe nicht leer: $(tr '\n' '|' < "$TMP/aus.$z.")"; fi
  # Seite 2: gefuellte Registry -> Bericht je Funktion
  if lauf "$z" p && grep -q '^\[PROFILE\] main: 1 calls' "$TMP/aus.$z.p"; then ok "$ziel mit --profile: Bericht fuer main"
  else nok "$ziel mit --profile: kein Bericht: $(tr '\n' '|' < "$TMP/aus.$z.p")"; fi
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
