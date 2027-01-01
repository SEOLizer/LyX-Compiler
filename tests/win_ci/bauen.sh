#!/usr/bin/env bash
# Baut die Pruefprogramme fuer die Windows-Laeufer (#4192).
set -eu
cd "$(dirname "$0")/../.."
A=out/arm64; X=out/x64
mkdir -p "$A" "$X" out/gen
bau() { local ziel=$1 src=$2 aus=$3; shift 3; ./lyxc --std-path=. -Itests/win_ci --target="$ziel" "$@" "$src" -o "$aus"; }
for p in ret ausgabe modul import; do
  bau windows-arm64 tests/win_ci/$p.lyx $A/$p.exe
  cp tests/win_ci/$p.out $A/
done
cp tests/win_ci/lauf.ps1 $A/
