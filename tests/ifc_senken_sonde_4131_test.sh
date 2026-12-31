#!/usr/bin/env bash
# tests/ifc_senken_sonde_4131_test.sh -- #4131: das Senkenregister am Uebersetzer
# messen. Stichprobe aus fuenf Units; alle 1620 Stellen misst
# `python3 -I tools/ifc_senken_sonde.py` (Minuten, darum nicht hier).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
command -v python3 >/dev/null 2>&1 || { echo "HINWEIS: python3 fehlt"; exit 0; }
units="std.hash std.uuid std.lfd_factory std.net.imap std.lyxvision.view"
aus="$(LYXC="$LYXC" timeout 900 python3 -I "$ROOT/tools/ifc_senken_sonde.py" $units)"; rc=$?
[ $rc = 0 ] || { echo "FAIL sonde: rc $rc $aus"; exit 1; }
ist="$(grep '^still ' <<<"$aus" | LC_ALL=C sort)"
soll="$(grep '^still ' "$ROOT/tests/ifc_senken_still.txt" | LC_ALL=C sort)"
n="$(sed -n 's/^Stellen \([0-9]*\).*/\1/p' <<<"$aus")"
if [ "$ist" = "$soll" ] && [ "${n:-0}" -ge 30 ]; then echo "PASS stille_stellen ($n Stellen)"; echo "ALL PASS"; exit 0; fi
echo "FAIL stille_stellen ($n Stellen):"; diff <(echo "$soll") <(echo "$ist")
exit 1
