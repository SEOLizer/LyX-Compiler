#!/usr/bin/env bash
# tests/arm64_segmente_3611_test.sh — #3611: arm64-Erzeugnis mit Modulvariablen
# hatte EIN PT_LOAD-Segment mit RWE (W^X verletzt). Ursache: writeELF in
# src/lyxc.lyx legte Code und globals-.data in dasselbe Segment mit p_flags 7.
#
# Wirkung am Erzeugnis: kein LOAD-Segment mit W und X zugleich; das Programm
# mit Modulvariablen laeuft unter qemu-aarch64 und liefert 42 (Schreibzugriffe
# auf die Modulvariable kommen an). Gegenprobe: ohne Modulvariable bleibt es
# bei einem Segment, und das ist ebenfalls nicht RWE.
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

if ! command -v readelf >/dev/null 2>&1; then echo "FAIL readelf fehlt — NICHT gemessen"; exit 1; fi
if [ -z "$QEMU_ARM64" ]; then echo "FAIL qemu-aarch64 fehlt — NICHT gemessen"; exit 1; fi

cat > "$TMP/gbl.lyx" <<'LYX'
unit main;
var g: int64 := 5;
fn main(): int64 { g := g + 37; PrintInt(g); PrintStr(" "); return 0; }
LYX
cat > "$TMP/ohne.lyx" <<'LYX'
unit main;
fn main(): int64 { PrintInt(42); PrintStr(" "); return 0; }
LYX

for f in gbl ohne; do
  ( cd "$ROOT" && timeout 240 "$LYXC" --std-path="$ROOT" --target=arm64 "$TMP/$f.lyx" -o "$TMP/$f" ) >"$TMP/$f.log" 2>&1 \
    || { nok "$f: Uebersetzung rc!=0"; continue; }
  if readelf -lW "$TMP/$f" | grep '^ *LOAD' | grep -q 'RWE'; then
    nok "$f: LOAD-Segment mit RWE (W^X verletzt)"
  else ok "$f: kein LOAD-Segment mit W und X zugleich"; fi
done

out="$(timeout 60 "$QEMU_ARM64" "$TMP/gbl"; echo "rc=$?")"
if [ "$out" = "42 rc=0" ]; then ok "gbl laeuft unter qemu: 42"; else nok "gbl unter qemu: erwartet '42 rc=0', bekam '$out'"; fi
out="$(timeout 60 "$QEMU_ARM64" "$TMP/ohne"; echo "rc=$?")"
if [ "$out" = "42 rc=0" ]; then ok "ohne laeuft unter qemu: 42"; else nok "ohne unter qemu: erwartet '42 rc=0', bekam '$out'"; fi

echo "ERGEBNIS: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
