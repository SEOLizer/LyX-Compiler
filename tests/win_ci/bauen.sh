#!/usr/bin/env bash
# Baut die Pruefprogramme fuer die Windows-Laeufer (#4192, #3290, #3324).
set -eu
cd "$(dirname "$0")/../.."
mkdir -p out/arm64 out/x64
for p in ret ausgabe modul import; do
  ./lyxc --std-path=. -Itests/win_ci --target=windows-arm64 tests/win_ci/$p.lyx -o out/arm64/$p.exe
  cp tests/win_ci/$p.out out/arm64/
done
cp tests/win_ci/lauf.ps1 out/arm64/
