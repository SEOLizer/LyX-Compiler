#!/usr/bin/env bash
# #4132: unabhaengige Gegenpruefung des Befehlsdekodierers, den lyxc-capcheck mit
# lyxc teilt.
#
#   lyxc-capcheck ... --befehle > liste
#   tools/befehlsgrenzen.sh <elf> liste       rc 0 = objdump liest dieselben Grenzen
#
# Je lueckenloser Folge gelesener Befehle dekodiert objdump ab deren Anfang neu;
# ein linearer Durchlauf ueber das ganze Segment geht an Daten im Code verloren.
[ $# = 2 ] && [ -r "$1" ] && [ -r "$2" ] || { echo "Aufruf: $0 <elf> <liste>" >&2; exit 2; }
command -v objdump >/dev/null 2>&1 || { echo "objdump fehlt" >&2; exit 2; }
rc=0; n=0
while read -r von bis soll; do
  n=$((n + 1))
  ist="$(objdump -D -b binary -m i386:x86-64 -z --no-show-raw-insn --start-address="$von" --stop-address=$((bis + 16)) "$1" \
    | awk -F'\t' -v bis="$bis" '/^ *[0-9a-f]+:\t/ { a=$1; gsub(/[ :]/,"",a); d=0; for (i=1;i<=length(a);i++) d=d*16+index("123456789abcdef",substr(a,i,1)); if (d<=bis) printf "%d ", d }')"
  [ "$ist" = "$soll " ] || { echo "Befehlsgrenze weicht von objdump ab ab Dateistelle $von: lyxc-capcheck [$soll] objdump [$ist]"; rc=1; }
done < <(awk '$1=="befehl" { print $2, $3 }' "$2" | sort -n -u | awk '
  function ende() { if (z != "") print von, bis, z " " bis }
  { if ($1 != bis) { ende(); von=$1; z=$1 } else z=z " " $1; bis=$1+$2 }
  END { ende() }')
[ $n -gt 0 ] || { echo "keine Befehle in der Liste" >&2; exit 2; }
exit $rc
