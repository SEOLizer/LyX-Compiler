#!/usr/bin/env bash
# tests/inline_feld_arg_3810_test.sh -- #3810: ein inline liegendes Array-Feld (`h.a`) als
# Argument fuer einen Array-Parameter. Der Parameter erwartet den {cap,len}-Kopf eines
# eigenen Arrays; das Feld hat keinen. Vorher: feste Form (`int64[4]`, `[4]int64`)
# uebersetzte und endete mit SIGSEGV (rc 139); `array<T>` wurde schon abgewiesen.
# Jetzt werden alle Formen laut abgewiesen. Gegenprobe: ein lokales Array geht.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
H='type H = struct { n: int64; a: [4]int64; };'
nein() {
  printf '%s\nfn sum(x: %s): int64 { return x[0] + x[1]; }\nfn main(): int64 { var h: H; h.a[0] := 1; h.a[1] := 2; PrintInt(sum(h.a)); return 0; }\n' "$H" "$2" > "$TMP/$1.lyx"
  "$LYXC" "$TMP/$1.lyx" -o "$TMP/$1" >/dev/null 2>"$TMP/$1.err"; rc=$?
  if [ $rc -ne 0 ] && grep -q "Feld als Argument fuer einen Array-Parameter" "$TMP/$1.err"; then echo "PASS $2 abgewiesen"; else echo "FAIL $2: rc=$rc $(grep -m1 -i error "$TMP/$1.err")"; FAIL=1; fi
}
nein f1 'int64[4]'
nein f2 '[4]int64'
nein f3 'array<int64>'
printf 'fn sum(x: int64[4]): int64 { return x[0] + x[1]; }\nfn main(): int64 { var a: int64[4]; a[0] := 1; a[1] := 2; PrintInt(sum(a)); return 0; }\n' > "$TMP/ok.lyx"
"$LYXC" "$TMP/ok.lyx" -o "$TMP/ok" >/dev/null 2>&1 || { echo "FAIL lokales Array: uebersetzt nicht"; FAIL=1; }
got="$("$TMP/ok" 2>&1)"
if [ "$got" = 3 ]; then echo "PASS lokales Array als Argument"; else echo "FAIL lokales Array: '$got'"; FAIL=1; fi
exit $FAIL
