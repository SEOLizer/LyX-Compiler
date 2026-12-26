#!/usr/bin/env bash
# tests/cdc_path_doppelt_test.sh -- dasselbe Recht mit und ohne path: wird abgewiesen
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1"; FAIL=1; }
M='fn main(): int64 { return 0; }'
bau() { printf '%b\n' "$2" > "$TMP/$1.lyx"; rm -f "$TMP/$1"
  (cd "$TMP" && timeout 120 "$LYXC" "$1.lyx" --std-path="$ROOT" -o "$1" > "$1.o" 2>&1); }
gut() { if bau "$1" "$2"; then ok "$1"; else nok "$1: $(grep -a error "$TMP/$1.o" | head -3)"; fi; }
schlecht() { if bau "$1" "$3"; then nok "$1: uebersetzt"; return; fi
  if grep -aqF -- "$2" "$TMP/$1.o" && [ ! -e "$TMP/$1" ]; then ok "$1"; else nok "$1: $(grep -a 'error\|CDC' "$TMP/$1.o" | head -3)"; fi; }

W='fn main(): int64 { var b: int64 := alloc(8); poke8(b, 120); return 0; }'
schlecht liste     "CDC005: fs.write" '@capabilities([system.exit, fs.write(path: "/tmp/x"), fs.write])\n'"$M"
schlecht vorher    "CDC005: fs.write" '@capabilities([fs.write, fs.write(path: "/tmp/x")])\n'"$M"
schlecht zweilisten "CDC005: fs.read" '@capabilities([fs.read(path: "/etc")])\nfn g() {}\n@capabilities([fs.read])\nfn f() {}\n'"$M"
schlecht gruppe    "CDC005" '@capabilities([fs.write(path: "/tmp/x"), fs.mutate])\n'"$M"
gut port_vereinigt '@capabilities([network.tcp.connect(port: 443), network.tcp.connect])\n'"$M"
gut zwei_pfade '@capabilities([fs.write(path: "/tmp/x"), fs.write(path: "/tmp/y")])\n'"$M"
gut anderes_recht '@capabilities([fs.write(path: "/tmp/x"), fs.read])\n'"$M"
gut doppelt_nackt "@capabilities([fs.read, fs.read])\n$M"
# gilt fuer jedes Ziel, nicht nur fuer das Backend mit Landlock
for t in lyxos win64 arm64 riscv64 wasm32; do
  printf '@capabilities([fs.write(path: "/tmp/x"), fs.write])\n%s\n' "$M" > "$TMP/z_$t.lyx"; rm -f "$TMP/z_$t"
  if (cd "$TMP" && timeout 120 "$LYXC" "z_$t.lyx" --std-path="$ROOT" --target=$t -o "z_$t" > "z_$t.o" 2>&1); then nok "$t: uebersetzt";
  elif grep -q CDC005 "$TMP/z_$t.o" && [ ! -e "$TMP/z_$t" ]; then ok "$t"; else nok "$t: $(grep -a error "$TMP/z_$t.o" | head -2)"; fi
done
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
