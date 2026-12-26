#!/usr/bin/env bash
# tests/karte_marken_4108_test.sh -- #4108: die Abbildkarte ordnet Code hinter
# einem Lambda der aeusseren Funktion zu und jeden Laufzeithelfer sich selbst.
# Vorher: getpid hinter dem Lambda unter __anon_0, mmap/munmap unter
# __lyx_f64_to_str_chk.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cat > "$TMP/p.lyx" <<'LYX'
fn aussen(n: int64): int64 {
  var f: fn(int64): int64 := fn(x: int64): int64 { return x + 10; };
  var p: int64 := sys_getpid();
  if (n > 0 && p > 0) { return f(aussen(n - 1)); }   // Aufruf hinter dem Lambda: an den ANFANG
  return f(0);
}
fn main(): int64 {
  var m: Map<int64, int64>;
  m[1] := aussen(3);
  return m[1];
}
LYX
if ! "$LYXC" --std-path="$ROOT" "$TMP/p.lyx" --map-file -o "$TMP/p" > "$TMP/o" 2>&1; then
  echo "FAIL Uebersetzung: $(cat "$TMP/o")"; exit 1; fi
"$TMP/p"; rc=$?
if [ $rc -eq 40 ]; then echo "PASS Lauf = 40"; else echo "FAIL Lauf rc=$rc statt 40"; FAIL=1; fi
if LC_ALL=C grep -qP '[^\x20-\x7e]' "$TMP/p.map"; then echo "FAIL Karte enthaelt Steuerbytes"; FAIL=1; else echo "PASS Karte ist reiner Text"; fi
python3 -I "$ROOT/tools/effekt_scan.py" stellen "$TMP/p" "$TMP/p.map" > "$TMP/s" || { echo "FAIL effekt_scan"; exit 1; }
# Funktion je Syscall-Nummer: genau diese Menge.
prueft() { # NUMMER ERWARTETE-FUNKTIONEN
  local ist; ist="$(awk -v n="$1" '$3==n{print $1}' "$TMP/s" | sort -u | tr '\n' ' ')"
  if [ "$ist" = "$2 " ]; then echo "PASS Syscall $1 in $2"; else echo "FAIL Syscall $1 in [$ist] statt [$2]"; FAIL=1; fi
}
prueft 39 "aussen"
prueft 11 "__lyx_h_map_kern"
prueft 318 "__lyx_canary_init"
if grep -qE '^(__lyx_f64_to_str_chk|<startblock>|__anon)' "$TMP/s"; then
  echo "FAIL Syscall unter fremder Marke:"; cat "$TMP/s"; FAIL=1
else echo "PASS keine Stelle unter f64_to_str_chk/startblock/__anon"; fi
# DWARF: der Code HINTER dem Lambda gehoert zur aeusseren Funktion.
if command -v addr2line >/dev/null; then
  "$LYXC" --std-path="$ROOT" "$TMP/p.lyx" --debug --map-file -o "$TMP/d" > "$TMP/o" 2>&1 || { echo "FAIL --debug"; exit 1; }
  adr="$(awk '$4=="aussen" && $3==0 {print $1}' "$TMP/d.map")"
  fn="$(addr2line -f -e "$TMP/d" "$(printf '0x%x' $((adr + 4)))" | head -1)"
  if [ "$fn" = "aussen" ]; then echo "PASS addr2line hinter dem Lambda: aussen"; else echo "FAIL addr2line hinter dem Lambda: $fn"; FAIL=1; fi
  # Die andere Seite: IM Lambda bleibt es das Lambda, und auch verschachtelt genau ein Eintrag.
  adr="$(awk '$4=="__anon_0" {print $1; exit}' "$TMP/d.map")"
  fn="$(addr2line -f -e "$TMP/d" "$(printf '0x%x' $((adr + 4)))" | head -1)"
  if [ "$fn" = "__anon_0" ]; then echo "PASS addr2line im Lambda: __anon_0"; else echo "FAIL addr2line im Lambda: $fn"; FAIL=1; fi
  printf 'fn main(): int64 {\n  var f: fn(int64): int64 := fn(x: int64): int64 {\n    var g: fn(int64): int64 := fn(y: int64): int64 { return y; };\n    return g(x);\n  };\n  return f(0);\n}\n' > "$TMP/n.lyx"
  "$LYXC" --std-path="$ROOT" "$TMP/n.lyx" --debug -o "$TMP/n" > "$TMP/o" 2>&1 || { echo "FAIL verschachtelt: $(cat "$TMP/o")"; exit 1; }
  k="$(readelf --debug-dump=info "$TMP/n" | grep -c 'DW_AT_name.*__anon_0')"
  if [ "$k" = 1 ]; then echo "PASS __anon_0 genau einmal in .debug_info"; else echo "FAIL __anon_0 ${k}x in .debug_info"; FAIL=1; fi
else echo "FAIL addr2line fehlt -- NICHT gemessen"; FAIL=1; fi
exit $FAIL
