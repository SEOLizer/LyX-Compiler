#!/usr/bin/env bash
# tests/std_import_mehrdeutig_test.sh — eine neue Import-Kante in std/ macht
# Symbole transitiv sichtbar und bricht Programme mit "mehrdeutiges Symbol":
# vector -> i128 -> std.alloc (gegen src.std.alloc), uuid -> std.time (gegen
# std.qt5_core). Jedes Paar muss uebersetzen; gestartet wird nicht (die
# Kollision ist ein sema-Fehler, und dem CI-Laeufer fehlt libQt5Core).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$ROOT/tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
for paar in src.std.alloc:std.vector src.std.alloc:std.rect src.std.alloc:std.circle \
            src.std.alloc:std.result src.std.alloc:std.vector_batch std.qt5_core:std.uuid; do
  printf 'import %s;\nimport %s;\nfn main(): int64 { return 0; }\n' "${paar%:*}" "${paar#*:}" >"$TMP/p.lyx"
  if "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" >"$TMP/c.log" 2>&1; then
    echo "PASS $paar"
  else
    echo "FAIL $paar: $(grep -m1 error "$TMP/c.log")"; FAIL=1
  fi
  rm -f "$TMP/p"
done
exit $FAIL
