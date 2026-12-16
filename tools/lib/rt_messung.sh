# tools/lib/rt_messung.sh -- gemeinsame Hilfen der Zeitmessungen (#3011-#3015). Nur sourcen.
#
# Rauschen: Spannweite der mittleren 60 % (ohne unterstes und oberstes Fuenftel), Lage: Median.
# Fremde Last: belegte CPUs in 1 s aus /proc/stat (NICHT loadavg: das enthaelt die eigene Last
# der Vorlaeufe). Ueber RT_LAST_MAX (Standard 0,25 je CPU) ist das Urteil NICHT MESSBAR (rc 2).
# RT_LAST_PRUEFEN=0 schaltet die Pruefung aus (nur fuer Tests der Logik).

CPUS="${CPUS:-$(lscpu -p=CPU --online 2>/dev/null | grep -vc '^#')}"
LAST_MAX="${RT_LAST_MAX:-$(awk -v c="$CPUS" 'BEGIN { printf "%.2f", c * 0.25 }')}"

ZAHL() { sed -n "s/^$1=\\([0-9-]*\\).*/\\1/p" | head -1; }
med() { sort -n | awk '{v[NR]=$1} END { if (NR) print v[int((NR+1)/2)]; else print 0 }'; }
rausch() { sort -n | awk '{v[NR]=$1} END { if (NR < 2) { print 0; exit }
  lo = int(NR * 0.2) + 1; hi = NR - int(NR * 0.2); print v[hi] - v[lo] }'; }
last1() {
  local a b; a="$(awk 'NR==1 { t=0; for (i=2;i<=NF;i++) t+=$i; print t, $5+$6 }' /proc/stat)"; sleep 1
  b="$(awk 'NR==1 { t=0; for (i=2;i<=NF;i++) t+=$i; print t, $5+$6 }' /proc/stat)"
  awk -v a="$a" -v b="$b" -v c="$(nproc --all)" 'BEGIN { split(a, x, " "); split(b, y, " "); dt = y[1]-x[1]; if (dt <= 0) { print 0; exit } printf "%.2f", (1 - (y[2]-x[2])/dt) * c }'
}
lastpruefung() {
  [ "${RT_LAST_PRUEFEN:-1}" = 0 ] && return 0
  local l; l="$(last1)"
  if awk -v l="$l" -v m="$LAST_MAX" 'BEGIN { exit !(l > m) }'; then
    echo "NICHT MESSBAR: fremde Last (belegte CPUs, 1 s) $l > $LAST_MAX (Grenze je $CPUS CPUs): andere Last, Zeiturteil ausgesetzt"
    return 1
  fi
  return 0
}
