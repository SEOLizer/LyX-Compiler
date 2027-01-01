#!/usr/bin/env bash
# std.media core: time rescaling, handle table, memory/push/file sources.
# Needs no backend library, so it always runs.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

"$LYXC" "$ROOT/tests/media/core.lyx" -o "$TMP/core" --std-path="$ROOT" > "$TMP/build.log" 2>&1 \
  || { echo "FAIL build"; tail -5 "$TMP/build.log"; exit 1; }
printf '#x\nsecond line\n' > "$TMP/hash.txt"
( ulimit -v 2000000; timeout 60 "$TMP/core" "$TMP/hash.txt" ); rc=$?
[ $rc -eq 0 ] || { echo "FAIL core rc=$rc"; exit 1; }
# rights: sources without file access need none, the file source only reads
cat > "$TMP/g0.lyx" <<'LYX'
import std.media grant [];
import std.media.source grant [];
fn main(): int64 { return 0; }
LYX
cat > "$TMP/g1.lyx" <<'LYX'
@capabilities([fs.read, fs.meta])
unit g1;
import std.media.file grant [fs.read, fs.meta];
fn main(): int64 { return 0; }
LYX
cat > "$TMP/g2.lyx" <<'LYX'
@capabilities([fs.meta])
unit g2;
import std.media.file grant [fs.meta];
fn main(): int64 { return 0; }
LYX
for p in g0 g1; do
  "$LYXC" "$TMP/$p.lyx" -o "$TMP/$p" --std-path="$ROOT" > "$TMP/$p.log" 2>&1 || { echo "FAIL $p does not build"; tail -5 "$TMP/$p.log"; exit 1; }
done
"$LYXC" "$TMP/g2.lyx" -o "$TMP/g2" --std-path="$ROOT" > "$TMP/g2.log" 2>&1 && { echo "FAIL file source built without fs.read"; exit 1; }
grep -q 'fs\.read' "$TMP/g2.log" || { echo "FAIL g2 failed for another reason"; tail -5 "$TMP/g2.log"; exit 1; }
# #4207: the package build compiles these units for lyxos too
for u in source file decode demux; do
  ( ulimit -v 4000000; timeout 300 "$LYXC" --std-path="$ROOT" --compile-unit "$ROOT/std/media/$u.lyx" --target=lyxos -o "$TMP/$u.lyu" ) > "$TMP/$u.log" 2>&1
  [ $? -eq 0 ] && [ -s "$TMP/$u.lyu" ] || { echo "FAIL std.media.$u does not build for lyxos"; tail -5 "$TMP/$u.log"; exit 1; }
done
echo "PASS media core"
