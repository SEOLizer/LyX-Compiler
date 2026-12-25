#!/usr/bin/env bash
# tests/effekt_tabelle_3670_test.sh -- #3670: Effektspezifikation je Intrinsic.
# Jedes Builtin hat einen Eintrag, die Tabelle widerspricht dem seccomp-Filter
# nicht.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
W="$ROOT/tools/effekt_tabelle_pruefen.py"

if LYXC="$LYXC" python3 -I "$W" eintraege > "$TMP/o" 2>&1; then echo "PASS $(tail -1 "$TMP/o")"
else echo "FAIL Eintraege: $(cat "$TMP/o")"; FAIL=1; fi
# Gegenprobe: ein neues Builtin ohne Eintrag macht die Pruefung rot.
if ! LYXC="$LYXC" python3 -I "$W" eintraege neues_builtin_ohne_eintrag > "$TMP/o" 2>&1 \
   && grep -q 'ohne Eintrag: neues_builtin_ohne_eintrag' "$TMP/o"; then echo "PASS Builtin ohne Eintrag wird gemeldet"
else echo "FAIL Gegenprobe Eintrag: $(cat "$TMP/o")"; FAIL=1; fi
if command -v strace >/dev/null 2>&1; then
  if LYXC="$LYXC" python3 -I "$W" filter > "$TMP/o" 2>&1; then echo "PASS $(tail -1 "$TMP/o")"
  else echo "FAIL Filterabgleich: $(cat "$TMP/o")"; FAIL=1; fi
else echo "FAIL strace fehlt: Filterabgleich nicht messbar"; FAIL=1; fi

exit $FAIL
