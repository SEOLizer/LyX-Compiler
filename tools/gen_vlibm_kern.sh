#!/bin/bash
# Erzeugt src/backend/vlibm_kern.lyx aus src/backend/vlibm_{trig,exp,log,tanh,atan2,pow}.s (#2901).
# Ohne Argument: schreiben. Mit Zieldatei: dorthin (Driftpruefung im Test).
set -eu
cd "$(dirname "$0")/.."
ziel=${1:-src/backend/vlibm_kern.lyx}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
hexvon() {
  as --64 "src/backend/vlibm_$1.s" -o "$T/$1.o"
  if readelf -r "$T/$1.o" | grep -q R_X86; then echo "Relokationen in vlibm_$1.s" >&2; exit 1; fi
  objcopy -O binary -j .text "$T/$1.o" "$T/$1.bin"
  xxd -p "$T/$1.bin" | tr -d '\n'
}
trig=$(hexvon trig); exp=$(hexvon exp); log=$(hexvon log); tanh=$(hexvon tanh); atan2=$(hexvon atan2); pow=$(hexvon pow)
{
  echo "// ERZEUGT von tools/gen_vlibm_kern.sh aus src/backend/vlibm_{trig,exp,log,tanh,atan2,pow}.s -- nicht von Hand aendern."
  echo "// Dieselben Bytes fuer codegen_x86 (ELF/PE) und emit_lyxos (#2901)."
  echo "unit src.backend.vlibm_kern;"
  echo
  echo "pub fn vlibmTrigBytes(): pchar { return \"$trig\"c; }"
  echo "pub fn vlibmExpBytes(): pchar { return \"$exp\"c; }"
  echo "pub fn vlibmLogBytes(): pchar { return \"$log\"c; }"
  echo "pub fn vlibmTanhBytes(): pchar { return \"$tanh\"c; }"
  echo "pub fn vlibmAtan2Bytes(): pchar { return \"$atan2\"c; }"
  echo "pub fn vlibmPowBytes(): pchar { return \"$pow\"c; }"
  echo
  echo "// Byte an Zeichenstelle i der Hexfolge."
  echo "fn _nib(c: int64): int64 { if (c <= 57) { return c - 48; } return c - 87; }"
  echo "pub fn vlibmByte(h: pchar, i: int64): int64 { return _nib(StrCharAt(h, i) & 255) * 16 + _nib(StrCharAt(h, i + 1) & 255); }"
} > "$ziel"
