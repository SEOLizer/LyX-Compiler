#!/usr/bin/env bash
# #3905 #3906 #4012 #3925 #3907 #3926: ZIP/RAR/TAR/zlib an Fremddaten.
# Die Eingaben stehen als feste Hex-Werte bzw. werden im Programm aus ihnen
# abgeleitet; gemessen wird die Wirkung (Waechterbytes, Rueckgabe, Inhalt).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
for src in "$ROOT"/tests/archiv/*.lyx; do
  n="$(basename "$src" .lyx)"
  if ! "$LYXC" --std-path="$ROOT" "$src" -o "$TMP/$n" >"$TMP/$n.log" 2>&1; then
    echo "FAIL $n uebersetzt nicht"; head -20 "$TMP/$n.log"; FAIL=1; continue
  fi
  ( cd "$TMP" && ulimit -v 3000000 && timeout 120 "./$n" ) >"$TMP/$n.aus" 2>&1; rc=$?
  cat "$TMP/$n.aus"
  if [ "$rc" -ne 0 ] || grep -q '^FAIL' "$TMP/$n.aus" || ! grep -q '^ENDE' "$TMP/$n.aus"; then
    echo "FAIL $n (rc=$rc)"; FAIL=1
  fi
done
[ "$FAIL" -eq 0 ]
