#!/usr/bin/env bash
# tests/win64_meminfo_3442_test.sh -- #3442: get_total_memory_mb / get_available_memory_mb
# auf win64. Vorher lasen beide /proc/meminfo; auf Windows gibt es die Datei nicht,
# die Lesung schlug still zu 0 fehl. Jetzt: GlobalMemoryStatusEx (Bytes).
#
# Gemessen:
#   1. ERZEUGNIS: der win64-Bau importiert GlobalMemoryStatusEx; der Bau alt (HEAD)
#      tut das nicht. Keine rohen Syscalls (0F 05) im Erzeugnis.
#   2. WERT: unter wine liefert der Aufruf den Gesamtspeicher, den Linux aus
#      /proc/meminfo liest (MemTotal, exakt). Verfehlt er, wuerde er 0 liefern.
#
# GRENZE: wine stellt /proc/meminfo selbst bereit. Der Altstand liefert deshalb unter
# wine denselben Wert; der Defekt (Datei fehlt auf echtem Windows) ist damit NICHT
# im Wertvergleich sichtbar. Die Unterscheidung traegt hier das Erzeugnis (Punkt 1).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$ROOT/tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }
if ! command -v wine >/dev/null 2>&1; then
  echo "SKIP wine nicht vorhanden"; echo "0 PASS, 0 FAIL"; exit 0
fi

printf 'import std.os;\nimport std.io;\nfn main(): int64 {\n  PrintStr(IntToStr(get_total_memory_mb()));\n  PrintStr(" ");\n  PrintStr(IntToStr(get_available_memory_mb()));\n  PrintStr("\\n");\n  return 0;\n}\n' > "$TMP/m.lyx"

if ( cd "$TMP" && timeout 240 "$LYXC" --std-path="$ROOT" m.lyx -o m_lin ) >"$TMP/lin.log" 2>&1 \
   && ( cd "$TMP" && timeout 240 "$LYXC" --std-path="$ROOT" m.lyx --target=win64 -o m_win.exe ) >"$TMP/win.log" 2>&1 \
   && [ -f "$TMP/m_win.exe" ]; then
  # 1. Erzeugnis
  if grep -q "GlobalMemoryStatusEx" "$TMP/m_win.exe"; then ok "[win64] Erzeugnis importiert GlobalMemoryStatusEx"
  else no "[win64] Erzeugnis ohne GlobalMemoryStatusEx"; fi
  n=$(python3 -I -c 'import sys;d=open(sys.argv[1],"rb").read();print(d.count(b"\x0f\x05"))' "$TMP/m_win.exe")
  if [ "$n" = "0" ]; then ok "[win64] keine rohen Syscalls im Erzeugnis"; else no "[win64] $n rohe 0F05-Paare"; fi
  # 2. Wert unter wine gegen Linux
  lin="$( cd "$TMP" && timeout 60 ./m_lin 2>/dev/null | tr -d '\r')"
  win="$( cd "$TMP" && WINEDEBUG=-all timeout 120 wine m_win.exe 2>/dev/null | tr -d '\r')"
  lt=${lin%% *}; la=${lin##* }; wt=${win%% *}; wa=${win##* }
  if [ "$wt" = "$lt" ] && [ "$lt" -gt 0 ] 2>/dev/null; then ok "[win64] Gesamtspeicher $wt MB == Linux MemTotal"
  else no "[win64] Gesamtspeicher '$wt' statt Linux '$lt'"; fi
  d=$(( wa - la )); [ "$d" -lt 0 ] && d=$(( -d ))
  if [ "$wa" -gt 0 ] 2>/dev/null && [ "$d" -le 512 ]; then ok "[win64] verfuegbar $wa MB (Linux $la MB, Abweichung $d)"
  else no "[win64] verfuegbar '$wa' (Linux '$la')"; fi
else
  no "Bau" "$(head -c 300 "$TMP/win.log")"
fi

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
