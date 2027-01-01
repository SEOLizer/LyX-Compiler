#!/usr/bin/env bash
# Baut die Pruefprogramme fuer die Windows-Laeufer (#4192, #3290, #3324).
set -eu
cd "$(dirname "$0")/../.."
A=out/arm64; X=out/x64
mkdir -p "$A" "$X" out/gen
bau() { local ziel=$1 src=$2 aus=$3; shift 3; ./lyxc --std-path=. -Itests/win_ci --target="$ziel" "$@" "$src" -o "$aus"; }
for p in ret ausgabe modul import; do
  bau windows-arm64 tests/win_ci/$p.lyx $A/$p.exe
  cp tests/win_ci/$p.out $A/
done
# #3290: AES-Mehrblock 571..574 gegen cryptography/FIPS-197
python3 -I tests/lib/aes_mehrblock_gen.py out/gen
bau windows-arm64 out/gen/mb.lyx  $A/mb.exe  --target-cpu=+aes
bau windows-arm64 out/gen/ctr.lyx $A/ctr.exe --target-cpu=+aes
cp out/gen/exp.txt $A/mb.out; cp out/gen/ctr_exp.txt $A/ctr.out
cp tests/win_ci/lauf.ps1 $A/
# #3324: Symlink/Readlink und Canary-Rueckfall (x64)
bau win64 tests/win_ci/symlink.lyx $X/symlink.exe
bau win64 tests/win_ci/canary.lyx  $X/canary.exe
cp tests/win_ci/symlink.ps1 tests/win_ci/canary.ps1 $X/
