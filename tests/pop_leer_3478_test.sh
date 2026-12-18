#!/usr/bin/env bash
# tests/pop_leer_3478_test.sh -- #3478: pop auf einem leeren dynamischen Array
# bricht mit Meldung (rc 1) ab; vorher lieferte es still 0. Beide Formen (nie
# angelegt / leer gepoppt), freie und Methodenform; die Gegenseite liefert Werte.
set -u
cd "$(dirname "$0")/.."
. "$(dirname "$0")/lib/qemu.sh"
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
prog() { printf 'fn P(v: int64) { PrintLn(v); }\nfn main(): int64 {\n    var a: array<int64>;\n%s\n    P(99);\n    return 0;\n}\n' "$2" > "$T/$1.lyx"; }
prog ok    '    push(a, 4); push(a, 5); P(pop(a)); P(a.pop());'
prog nie   '    P(pop(a));'
prog leer  '    push(a, 1); P(pop(a)); P(a.pop());'
for z in x86_64:- arm64:"${QEMU_ARM64:-}" riscv64:"${QEMU_RISCV64:-}"; do
  tz="${z%%:*}"; em="${z#*:}"
  if [ "$tz" = x86_64 ]; then [ "$(uname -m)" = "x86_64" ] || continue; em=; fi
  if [ "$tz" != x86_64 ] && [ -z "$em" ]; then echo "HINWEIS: kein qemu fuer $tz"; continue; fi
  for n in ok nie leer; do
    case $n in
      ok)   soll=$'5\n4\n99'; src=0 ;;
      nie)  soll='pop from empty array'; src=1 ;;
      leer) soll=$'1\npop from empty array'; src=1 ;;
    esac
    if ! "$LYXC" --std-path="$PWD" "$T/$n.lyx" --target="$tz" -o "$T/$n.$tz" > "$T/bau.log" 2>&1; then
      nok "$n [$tz]" "Bau: $(tail -3 "$T/bau.log")"; continue
    fi
    aus="$($em "$T/$n.$tz" 2>&1)"; rc=$?
    if [ "$aus" = "$soll" ] && [ "$rc" = "$src" ]; then ok "$n [$tz]"; else nok "$n [$tz]" "rc=$rc '$aus'"; fi
  done
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
