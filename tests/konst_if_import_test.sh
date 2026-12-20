#!/usr/bin/env bash
# tests/konst_if_import_test.sh — eine `pub con` im @if-Block einer IMPORTIERTEN Unit ist auf
# dem IR-Weg (arm64, riscv64) sichtbar wie auf x86-64. Vorher: "Bezeichner 'WERT' ... keine
# bekannte Herkunft". Die Unit liegt im Testverzeichnis; der Zweig folgt dem Ziel
# (TARGET_IS_ARM64 bzw. TARGET_IS_RISCV64), x86-64 nimmt den @else-Zweig.
# Wirkung am Erzeugnis: Ausgabe "22 44" auf x86-64, "11 22" auf arm64 und riscv64.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case $LYXC in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac   # der Lauf wechselt ins Testverzeichnis
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt — NICHT gemessen"; exit 1; fi

cat > "$TMP/konst_if.lyx" <<'LYX'
unit konst_if;
@if (TARGET_IS_ARM64 || TARGET_IS_RISCV64) {
    pub con WERT := 11;
} @else {
    pub con WERT := 22;
}
pub fn holen(): int64 { return WERT * 2; }
LYX
cat > "$TMP/main.lyx" <<'LYX'
unit main;
import konst_if;
fn main(): int64 { PrintInt(WERT); PrintStr(" "); PrintInt(holen()); PrintStr("\n"); return 0; }
LYX

for z in x86_64 arm64 riscv64; do
  flag=""; emu=""; want="22 44"
  [ $z = arm64 ] && { flag="--target=arm64"; emu="$QEMU_ARM64"; want="11 22"; }
  [ $z = riscv64 ] && { flag="--target=riscv64"; emu="$QEMU_RISCV64"; want="11 22"; }
  if ! (cd "$TMP" && "$LYXC" $flag main.lyx --std-path="$ROOT" -o "$TMP/m.$z" >"$TMP/$z.log" 2>&1); then
    nok "$z uebersetzt nicht: $(tail -1 "$TMP/$z.log")"; continue; fi
  if [ -n "$emu" ]; then got=$($emu "$TMP/m.$z" 2>&1); else got=$("$TMP/m.$z" 2>&1); fi
  rc=$?; got=${got% }
  if [ "$rc" = 0 ] && [ "$got" = "$want" ]; then ok "$z"; else nok "$z: rc=$rc erhalten='$got' erwartet='$want'"; fi
done
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
