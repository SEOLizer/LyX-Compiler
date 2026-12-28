#!/usr/bin/env bash
# tests/arm64_selbstbau_4149_test.sh -- #4149: der fuer arm64 gebaute lyxc hing in
# irAddString. IRModule hatte dort keinen 8-Byte-Kopf (nur x86 gibt ihn schon bei
# Methoden), die IR_MOD_OFF_* lasen also das Nachbarfeld. Geprueft wird die Wirkung:
# der arm64-Compiler uebersetzt ein Programm byte-gleich wie der x86-Compiler.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
LYXC_TIMEOUT=1800; LYXC_VM_KB=$((8 * 1024 * 1024))
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
[ -n "$QEMU_ARM64" ] || { echo "SKIP: qemu fuer arm64 fehlt"; exit 77; }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
printf 'import std.io;\nfn main(): int64 { PrintStrLn("hallo"c); return 0; }\n' > "$TMP/y.lyx"
cd "$ROOT" || exit 1
(ulimit -v 8000000; timeout 1800 "$LYXC" --std-path="$ROOT" src/lyxc.lyx --target=arm64 -o "$TMP/lyxc.a64") >"$TMP/log" 2>&1 \
  || { echo "FAIL Bau: rc=$? $(tail -3 "$TMP/log")"; exit 1; }
(ulimit -c 0 -v 8000000; timeout 300 "$QEMU_ARM64" "$TMP/lyxc.a64" --std-path="$ROOT" "$TMP/y.lyx" --target=arm64 -o "$TMP/y.a64") >"$TMP/log" 2>&1 \
  || { echo "FAIL arm64-lyxc endet nicht oder bricht ab (rc=$?)"; exit 1; }
(ulimit -v 8000000; "$LYXC" --std-path="$ROOT" "$TMP/y.lyx" --target=arm64 -o "$TMP/y.x86") >"$TMP/log" 2>&1 \
  || { echo "FAIL Gegenstueck: $(grep -m1 -i error "$TMP/log")"; exit 1; }
cmp -s "$TMP/y.a64" "$TMP/y.x86" || { echo "FAIL Erzeugnisse weichen ab"; exit 1; }
[ "$("$QEMU_ARM64" "$TMP/y.a64")" = "hallo" ] || { echo "FAIL Programm laeuft nicht"; exit 1; }
echo "PASS arm64-Selbstbau"
