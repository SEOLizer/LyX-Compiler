#!/usr/bin/env bash
# Erzeugt src/backend/x86_hw_kern.lyx aus src/backend/x86_hw_kern.s (#2663, #3296).
# Aufruf: bash tools/gen_x86_hw_kern.sh [ZIEL]
set -euo pipefail
cd "$(dirname "$0")/.."
ziel=${1:-src/backend/x86_hw_kern.lyx}
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
as --64 src/backend/x86_hw_kern.s -o "$t/k.o"
{
  echo "// ERZEUGT von tools/gen_x86_hw_kern.sh aus src/backend/x86_hw_kern.s -- nicht von Hand aendern."
  echo "// Dieselben Bytes fuer codegen_x86 und emit_lyxos (#2663, #3296)."
  echo "unit src.backend.x86_hw_kern;"
  echo ""
  for k in ghash4:Ghash4 vnni256:Vnni256 vnni512:Vnni512 gfsbox:GfSbox gfinv:GfInvSbox gfmul:GfMul amxan:AmxEnable amxgemv:AmxGemv; do
    objcopy -O binary --only-section=".text.${k%:*}" --set-section-flags ".text.${k%:*}=alloc,contents,load" "$t/k.o" "$t/s.bin"
    echo "pub fn x86Hw${k#*:}(): pchar { return \"$(xxd -p "$t/s.bin" | tr -d '\n')\"c; }"
  done
} > "$ziel"
