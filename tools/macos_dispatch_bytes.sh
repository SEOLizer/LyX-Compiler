#!/usr/bin/env bash
# #3785: src/backend/arm64/macos_dispatch.s -> macos_dispatch.lyx (Hex-Bytes).
# Ausgabe auf stdout; braucht llvm-mc und llvm-objcopy.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
mc="$(command -v llvm-mc || command -v llvm-mc-21)"; oc="$(command -v llvm-objcopy || command -v llvm-objcopy-21)"
"$mc" -triple=aarch64-linux-gnu -filetype=obj "$ROOT/src/backend/arm64/macos_dispatch.s" -o "$TMP/d.o"
"$oc" -O binary --only-section=.text "$TMP/d.o" "$TMP/d.bin"
cat <<'H'
// ERZEUGT von tools/macos_dispatch_bytes.sh aus macos_dispatch.s -- nicht von
// Hand aendern. #3785: Syscall-Verteiler fuer macos-arm64.
unit src.backend.arm64.macos_dispatch;

pub fn MacosDispatchHex(): pchar {
H
echo "  return \"$(od -An -v -tx1 "$TMP/d.bin" | tr -d ' \n')\"c;"
echo "}"
