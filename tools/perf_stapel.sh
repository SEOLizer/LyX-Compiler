#!/usr/bin/env bash
# #3742: misst den Stapel je Zeile des Messauftrags und haengt
# `code=.. symbol=.. stack=N` an die Ergebnisdatei (statt Handeintrag).
# Das Programm braucht die Karte <programm>.map (lyxc --map-file); x86-64, gdb.
#
#   tools/perf_stapel.sh <auftrag> <ergebnis> <programm> [argumente...]
set -euo pipefail
export LC_ALL=C
[ $# -ge 3 ] || { sed -n '2,6p' "$0"; exit 2; }
auftrag="$1"; erg="$2"; prog="$3"; shift 3
case "$prog" in */*) ;; *) prog="./$prog" ;; esac
command -v gdb >/dev/null || { echo "gdb fehlt: kein Stapelwert" >&2; exit 1; }
[ -f "$prog.map" ] || { echo "Karte $prog.map fehlt (lyxc --map-file)" >&2; exit 1; }
# Ein Programm gehoert zu genau einem Code-Hash (die Suche schreibt mehrere,
# --perf-auftrag haengt an). Dass Programm und Hash zusammenpassen, sichert der
# Aufrufer: Auftrag neu anlegen, dann bauen.
[ "$(awk '{print $1}' "$auftrag" | sort -u | wc -l)" = 1 ] || { echo "Auftrag enthaelt mehrere Code-Hashes: je Programm ein eigener Auftrag" >&2; exit 1; }
rc=0
while read -r c s _; do
  sym="${s#symbol=}"
  adr="$(awk -v s="${sym//./_}" '$NF==s && $1 ~ /^0x/ {print $1; exit}' "$prog.map")"
  wert=""; anf=""
  if [ -n "$adr" ]; then
    read -r _ wert anf < <(STAPEL_ADR="$adr" STAPEL_ARGS="$*" gdb -q -batch -x "$(dirname "$0")/perf_stapel.py" "$prog" </dev/null 2>/dev/null | grep '^STAPEL') || true
  fi
  if [ -n "$wert" ]; then
    eingabe="$(IFS=,; echo "${*:--}")"
    echo "$c $s stack=$wert heap_anforderungen=$anf zaehler=gdb_stepi eingabe=${eingabe// /_}" >> "$erg"
  else echo "kein Stapelwert fuer $sym" >&2; rc=1; fi
done < <(sort -u "$auftrag")
exit $rc
