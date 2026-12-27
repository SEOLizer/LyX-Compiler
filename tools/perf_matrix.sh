#!/usr/bin/env bash
# #3745: Zielmatrix. Baut je Ziel ein eigenes Image mit eigenem Bericht; ein
# Ziel ohne bestandene Pruefung sperrt die Matrix.
#
#   tools/perf_matrix.sh <lyxc> <quelle> <ausgabeverzeichnis> <ziel>... [-- <lyxc-schalter>...]
set -uo pipefail
[ $# -ge 4 ] || { sed -n '2,5p' "$0"; exit 2; }
lyxc="$1"; q="$2"; aus="$3"; shift 3
ziele=(); while [ $# -gt 0 ] && [ "$1" != -- ]; do ziele+=("$1"); shift; done
[ "${1:-}" = -- ] && shift
mkdir -p "$aus"
rc=0
for z in "${ziele[@]}"; do
  rm -f "$aus/$z.bin" "$aus/$z.json"
  if "$lyxc" "$q" -o "$aus/$z.bin" --target="$z" --evidence-report="$aus/$z.json" "$@" > "$aus/$z.log" 2>&1 && [ -f "$aus/$z.bin" ]; then
    echo "$z: PASS"
  else
    rm -f "$aus/$z.bin"; rc=1
    echo "$z: FAIL $(grep -m1 -E 'error' "$aus/$z.log")"
  fi
done
if [ $rc = 0 ]; then echo "Matrix: PASS"; else echo "Matrix: gesperrt"; fi
exit $rc
