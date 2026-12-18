#!/usr/bin/env bash
# tests/zielreste_3483_test.sh -- #3483.
#   A. `a.data` / `a.len` auf parallel Array laeuft auf arm64 und riscv64 (= 42).
#      Vorher: IRO_MOVE ohne Emitter, Abbruch.
#   B. src.std.alloc: eine Anforderung ueber der Chunkgroesse mappt genau diese
#      Groesse (qemu-strace). Vorher +65536 -- auf LyxOS scheiterte so alloc(48 MB)
#      an der Kernelgrenze je Anforderung.
#   C. std.os abort(): win64 (wine) endet mit demselben Status 134 wie Linux.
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
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
bau() { ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$@" ) >"$TMP/bau.log" 2>&1; }

cat > "$TMP/pa.lyx" <<'LYX'
fn main(): int64 {
  var a: parallel Array<int64> = parallel Array<int64>(5);
  a[0] := 40;
  var d: int64 := a.data as int64;
  d := 0;
  d := a.data as int64;
  return peek64(a.data as int64) + peek64(d) + a.len - 43;
}
LYX
for t in arm64 riscv64; do
  q="$QEMU_ARM64"; [ $t = riscv64 ] && q="$QEMU_RISCV64"
  if bau --target=$t pa.lyx -o "pa_$t"; then
    ( ulimit -v 4000000; timeout 60 $q "$TMP/pa_$t" ); rc=$?
    if [ $rc = 42 ]; then ok "[$t] a.data/a.len = 42"; else nok "[$t] a.data/a.len rc=$rc statt 42"; fi
  else nok "[$t] parallel Array uebersetzt nicht: $(tail -2 "$TMP/bau.log")"; fi
done

cat > "$TMP/gr.lyx" <<'LYX'
import src.std.alloc;
fn main(): int64 {
  var p: int64 := alloc(300000000);
  poke8(p, 1);
  return 0;
}
LYX
if bau --target=arm64 gr.lyx -o gr; then
  s="$( ( "$QEMU_ARM64" -strace "$TMP/gr" 2>&1 >/dev/null ) | grep -o 'mmap(NULL,3000[0-9]*' | head -1)"
  if [ "$s" = "mmap(NULL,300000000" ]; then ok "grosser Arena-Chunk ohne Polster"; else nok "Arena-Chunk: '$s' statt mmap(NULL,300000000"; fi
else nok "gr.lyx uebersetzt nicht: $(tail -2 "$TMP/bau.log")"; fi

if command -v wine >/dev/null 2>&1; then
  printf 'import std.os;\nfn main(): int64 {\n  abort();\n  return 7;\n}\n' > "$TMP/ab.lyx"
  if bau ab.lyx -o ab_l && bau --target=win64 ab.lyx -o ab.exe; then
    ( timeout 30 "$TMP/ab_l" ) >/dev/null 2>&1; l=$?
    ( cd "$TMP" && WINEDEBUG=-all timeout 60 wine ab.exe ) >/dev/null 2>&1; w=$?
    if [ $l = 134 ] && [ $w = 134 ]; then ok "abort(): linux=134 win64=134"; else nok "abort(): linux=$l win64=$w"; fi
  else nok "ab.lyx uebersetzt nicht: $(tail -2 "$TMP/bau.log")"; fi
else echo "SKIP wine nicht vorhanden -- win64 abort NICHT gemessen"; fi
echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
