#!/usr/bin/env bash
# tests/pc_inventur_test.sh -- jede Zeile von `tools/pc_inventur.py pruefungen` steht so in docs/pc-bestand.md.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
if ! LYXC="$LYXC" python3 -I "$ROOT/tools/pc_inventur.py" pruefungen > "$TMP/o" 2>&1; then echo "FAIL Werkzeug: $(cat "$TMP/o")"; exit 1; fi
D="$ROOT/docs/pc-bestand.md"
fehlt() { grep '^| ' "$TMP/o" | grep -vxF -f "$1"; }   # Zeilen der Messung, die das Dokument nicht fuehrt
[ "$(grep -c '^| ' "$TMP/o")" -ge 8 ] || { echo "FAIL zu wenige Messzeilen"; exit 1; }
if ab="$(fehlt "$D")"; then echo "FAIL Dokument weicht ab: $ab"; exit 1; fi
echo "PASS Messung steht im Dokument"
# Gegenprobe: ein verfaelschter Messwert im Dokument muss auffallen.
sed 's/^\(| @stack_limit an Methode.*\)abgewiesen/\1uebersetzt/' "$D" > "$TMP/falsch.md"
if fehlt "$TMP/falsch.md" >/dev/null; then echo "PASS verfaelschtes Dokument wird gemeldet"; else echo "FAIL Gegenprobe blind"; exit 1; fi
