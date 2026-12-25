#!/usr/bin/env bash
# tests/emit_asm_label_4072_test.sh — #4072: die erste Funktion der Hauptdatei
# behaelt ihre Marke in --emit-asm, wenn Units importiert sind; keine Marke einer
# Unit liegt auf ihrer Adresse.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cat > "$TMP/u.lyx" <<'EOF'
unit u;
pub fn eins(): int64 { return 1; }
pub fn letzte(): int64 { return 2; }
EOF
for imp in "" "import u;" $'import std.io;\nimport u;'; do
  ruf=1; [ -n "$imp" ] && ruf="letzte()"
  printf '%s\nfn erste(): int64 { return %s; }\nfn main(): int64 { return erste(); }\n' "$imp" "$ruf" > "$TMP/a.lyx"
  if ! "$LYXC" "$TMP/a.lyx" --std-path="$ROOT" -I "$TMP" --emit-asm --map-file -o "$TMP/a" >"$TMP/log" 2>&1; then
    echo "FAIL Bau ($imp)"; FAIL=1; continue; fi
  adr=$(awk '$NF=="erste"{print $1}' "$TMP/a.map")
  namen=$(awk -v a="$adr" '$1==a{print $NF}' "$TMP/a.map" | tr '\n' ' ')
  # genau eine Marke an der Adresse, und im Listing steht sie vor genau diesem Befehl
  zeile=$(grep -A1 -x 'erste:' "$TMP/a.asm" | tail -1 | awk '{print "0x"$1}')
  if [ "$namen" = "erste " ] && [ "$zeile" = "$adr" ] && [ "$(grep -c '^erste:' "$TMP/a.asm")" = 1 ]; then
    echo "PASS erste ($imp)"
  else echo "FAIL erste ($imp): Marken='$namen' adr=$adr asm=$zeile"; FAIL=1; fi
done
exit $FAIL
