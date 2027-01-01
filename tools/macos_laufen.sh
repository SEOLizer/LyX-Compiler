#!/usr/bin/env bash
# Auf dem Mac: jedes Erzeugnis aus $1 laufen lassen, alle Fehlschlaege sammeln.
set -u
dir="$1"; arch="$2"; bad=0
lauf() { # name erwarteter-rc erwartete-ausgabe(regex) args...
  local n="$1" want="$2" pat="$3"; shift 3
  local f="$dir/${n}_$arch" out rc
  chmod +x "$f"
  out="$(cd "$dir" && "./${n}_$arch" "$@" 2>&1)"; rc=$?
  if [ "$rc" = "$want" ] && printf '%s' "$out" | grep -qE "$pat"; then echo "PASS $n rc=$rc"
  else
    echo "FAIL $n rc=$rc (erwartet $want): $out"; bad=1
    (cd "$dir" && lldb --batch -o run -k bt -k 'register read' -k 'disassemble -p -c 8' -- "./${n}_$arch" "$@" 2>&1 | tail -40)
  fi
}
lauf hallo 7 '^probe ok$'
lauf werte 0 '^ALL PASS 42$' eins zweiundzwanzig
if [ "$arch" = arm64 ]; then lauf ffi 0 '^FFI PASS$'; lauf ffi 0 '^cputs$'; fi   # extern fn gibt es nur auf arm64
exit $bad
