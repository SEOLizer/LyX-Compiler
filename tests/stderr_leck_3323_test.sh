#!/usr/bin/env bash
# tests/stderr_leck_3323_test.sh -- #3323: Fehlermeldungen von std.regress/std.meta auf stderr
# (Basisbaum: stdout) und RSS-Wachstum der std.cpu-Sysfs-Abfragen (Basisbaum je 100000
# Aufrufe: CpuGovernor 25004 kB, Erlaubt-Min/Nominal 56256 kB, CpuMessbedingungen 919764 kB).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
bauen() { # $1 Quelle (absolut), $2 Ziel
  if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$1" -o "$2" ) > "$TMP/b.log" 2>&1; then
    nok "$1 uebersetzt nicht: $(grep -m1 -i 'error' "$TMP/b.log")"; echo "--- $PASS PASS, $FAIL FAIL"; exit 1
  fi
}
bauen "$ROOT/tests/fehler_stderr_3323_probe.lyx" "$TMP/fehler_stderr_3323_probe"
bauen "$ROOT/tests/cpu_sysfs_leck_3323_probe.lyx" "$TMP/cpu_sysfs_leck_3323_probe"
ok "uebersetzt"
run() { ( ulimit -v 4000000; ulimit -c 0; timeout 120 "$TMP/fehler_stderr_3323_probe" "$1" 2>"$TMP/err" >"$TMP/out" ); echo $? ; }
pruefe() { # Modus, Meldung, erwarteter rc, erwartete stdout-Zeile ("" = leer)
  local rc; rc=$(run "$1")
  if [ "$rc" = "$3" ] && grep -q -- "$2" "$TMP/err" && ! grep -q -- "$2" "$TMP/out" && [ "$(cat "$TMP/out")" = "$4" ]; then ok "$1: '$2' nur auf stderr"
  else nok "$1: rc=$rc stderr='$(head -c 80 "$TMP/err")' stdout='$(head -c 80 "$TMP/out")'"; fi
}
pruefe r "Multikollinearitaet" 0 "ergebnis=0"
pruefe p "perfekte Anpassung" 0 "ergebnis=0"
pruefe m "ungueltige Parameter" 1 ""
for m in t z m; do
  w=$( ( ulimit -v 4000000; ulimit -c 0; timeout 120 "$TMP/cpu_sysfs_leck_3323_probe" "$m" 2>&1 ) | sed -n 's/^wachstum_kB=//p')
  if [ -n "$w" ] && [ "$w" -le 1024 ]; then ok "cpu-Modus $m: Wachstum $w kB je 100000 Aufrufe (Schwelle 1024)"
  else nok "cpu-Modus $m: Wachstum '$w' kB (Schwelle 1024)"; fi
done
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
