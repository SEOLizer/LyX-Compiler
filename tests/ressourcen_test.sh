#!/usr/bin/env bash
# tests/ressourcen_test.sh — Ressourcenpruefung (#3509), kurzer Lauf auf x86-64
# mit Gegenprobe: ohne die FREIGABE-Zeile MUSS dasselbe Programm rot sein.
# Alle Ziele: make ressourcen-lang.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
export LYXC
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 fehlt"; exit 0; }
FAIL=0

RES_ZIELE=x86 bash "$ROOT/tools/ressourcen.sh" || FAIL=1

for p in alloc_free:vmhwm datei:fds klasse_virtuell:vmhwm klasse_flucht:vmhwm; do
  sed '/\/\/ FREIGABE/d' "$ROOT/tests/ressourcen/${p%:*}.lyx" > "$TMP/ohne_${p%:*}.lyx"
  if out="$(RES_ZIELE=x86 bash "$ROOT/tools/ressourcen.sh" "$TMP/ohne_${p%:*}.lyx")" ||
     ! grep -q "waechst mit der Wiederholung.* ${p#*:} " <<<"$out"; then
    echo "FAIL Gegenprobe ${p%:*}: fehlende Freigabe nicht gemeldet"; echo "$out"; FAIL=1
  else echo "PASS Gegenprobe ${p%:*}"; fi
done
exit $FAIL
