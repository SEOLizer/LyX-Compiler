#!/usr/bin/env bash
# #3742: Messlaeufer. Liest den Messauftrag von `lyxc --perf-auftrag`, startet
# je Code-Hash das Programm mit `messen` auf einem festen Kern und schreibt die
# Ergebnisdatei fuer `lyxc --perf-messung`. Rohwerte bleiben neben der
# Ergebnisdatei (<ergebnis>.roh.<hash>).
#
#   tools/perf_messen.sh <auftrag> <ergebnis> <programm | kandidatenverzeichnis> [kern] [messen|abnahme]
#   tools/perf_messen.sh --auswerten <rohdatei> <hash> <symbol>
#   tools/perf_messen.sh --abnahme <auftrag> <ergebnis> <abnahme-ergebnis>
#
# Zurueckgehaltener Korpus: mit `abnahme` rechnet das Programm Eingaben, die in
# keine Auswahl eingehen (Zeilen mit korpus=abnahme, lyxc ueberliest sie).
# Feste Regel von --abnahme, je Symbol und Code: alle Werte zuverlaessig, keine
# Klasse doppelt, groesstes p99 der Abnahme <= 105 % des groessten p99 der
# Auswahlmessung, beide <= ziel. Die Entscheidung mit den Pruefsummen der Eingaben
# steht in <abnahme-ergebnis>.entscheid.
#
# Programmausgabe: "Z core_cycles|fehlt", "R <rahmen>", "K <klasse> <kalt>",
# "S <klasse> <wert>", "D <klasse> <takte je aufruf am Stueck>". Die
# Kandidaten laufen nacheinander, nicht verschraenkt. p99 je Klasse ist der sortierte Wert am Rang
# ceil(0,99 * n), Zaehlung ab 1. Kein Wert wird verworfen.
set -euo pipefail
export LC_ALL=C

auswerten() { # rohdatei hash symbol
  local roh="$1" hash="$2" sym="$3" z rahmen klassen k n rang p99 med max kalt durch gut
  z="$(awk '$1=="Z"{print $2; exit}' "$roh")"
  if [ "$z" != core_cycles ]; then
    echo "code=$hash symbol=$sym zaehler=fehlt klasse=- n=0 p99=0 zuverlaessig=nein"
    return
  fi
  rahmen="$(awk '$1=="R"{print $2}' "$roh" | sort -n | awk '{a[NR]=$1} END{if (NR) print a[int((NR+1)/2)]; else print 0}')"
  klassen="$(awk '$1=="S"{print $2}' "$roh" | sort -u)"
  for k in $klassen; do
    read -r n p99 med max < <(awk -v k="$k" '$1=="S" && $2==k {print $3}' "$roh" | sort -n |
      awk '{a[NR]=$1} END{r=int((99*NR+99)/100); print NR, a[r], a[int((NR+1)/2)], a[NR]}')
    kalt="$(awk -v k="$k" '$1=="K" && $2==k {print $3; exit}' "$roh")"
    durch="$(awk -v k="$k" '$1=="D" && $2==k {print $3; exit}' "$roh")"
    # Messrahmen zu gross oder zu wenige Werte: kein belastbarer Einzelaufruf.
    gut=ja
    if [ "$n" -lt 1000 ] || [ $((rahmen * 2)) -gt "$p99" ]; then gut=nein; fi
    echo "code=$hash symbol=$sym zaehler=core_cycles klasse=$k n=$n p99=$p99 median=$med max=$max rahmen=$rahmen kalt=${kalt:-0} durchsatz=${durch:--} zuverlaessig=$gut"
  done
}

abnahme() { # auftrag ergebnis abnahme-ergebnis
  local entsch="$3.entscheid" rc=0
  {
    echo "# regel: abnahme_p99 <= 105% auswahl_p99; beide <= ziel"
    sha256sum "$1" "$2" "$3" "$3".roh.* 2>/dev/null | sed 's/^/# sha256 /'
    awk '
      function feld(k,  i, a) { for (i = 1; i <= NF; i++) { split($i, a, "="); if (a[1] == k) return a[2] } return "" }
      FNR == 1 { datei++ }
      /^#/ || NF == 0 { next }
      datei == 1 { s = feld("code") " " feld("symbol"); ziel[s] = feld("ziel") + 0; next }
      { s = feld("code") " " feld("symbol"); k = s " " feld("klasse"); p = feld("p99") + 0
        if (feld("p99") == "") next
        if (feld("zuverlaessig") != "ja" || feld("zaehler") != "core_cycles") schlecht[s] = "unzuverlaessig"
        if (datei == 2 && feld("korpus") == "") { auswahl[k] = 1; if (p > a[s]) a[s] = p }
        if (datei == 3 && feld("korpus") == "abnahme") { if (k in auswahl) schlecht[s] = "Klasse doppelt"; if (p > b[s]) b[s] = p } }
      END {
        for (s in ziel) {
          g = ""
          if (!(s in a)) g = "keine Auswahlmessung"
          else if (!(s in b)) g = "keine Abnahmemessung"
          else if (s in schlecht) g = schlecht[s]
          else if (b[s] * 100 > a[s] * 105) g = "ueber 105 % der Auswahl"
          else if (a[s] > ziel[s] || b[s] > ziel[s]) g = "ueber dem Ziel"
          printf "ABNAHME %s %s auswahl=%d abnahme=%d ziel=%d%s\n", (g == "" ? "PASS" : "FAIL"), s, a[s], b[s], ziel[s], (g == "" ? "" : " grund: " g)
          if (g != "") fehl = 1
          n++
        }
        exit (n == 0 || fehl)
      }' "$1" "$2" "$3"
  } > "$entsch" || rc=1
  cat "$entsch"
  return $rc
}

if [ "${1:-}" = --auswerten ]; then auswerten "$2" "$3" "$4"; exit; fi
if [ "${1:-}" = --abnahme ]; then abnahme "$2" "$3" "$4"; exit; fi
[ $# -ge 3 ] || { sed -n '2,21p' "$0"; exit 2; }
auftrag="$1"; erg="$2"; ziel="$3"; kern="${4:-0}"; modus="${5:-messen}"
korpus=""; [ "$modus" = abnahme ] && korpus=" korpus=abnahme"
cpu="$(awk -F': ' '/model name/{print $2; exit}' /proc/cpuinfo)"
{
  echo "# cpu: $cpu"
  echo "# kernel: $(uname -r)"
  echo "# governor: $(cat /sys/devices/system/cpu/cpu$kern/cpufreq/scaling_governor 2>/dev/null || echo unbekannt)"
  echo "# last: $(cat /proc/loadavg)"
  echo "# kern: $kern"
} > "$erg"
if [ ! -d "$ziel" ] && [ "$(awk '{print $1}' "$auftrag" | sort -u | wc -l)" != 1 ]; then
  echo "Auftrag enthaelt mehrere Code-Hashes: Kandidatenverzeichnis angeben" >&2; exit 1
fi
sort -u "$auftrag" | while read -r c s _; do
  hash="${c#code=}"; sym="${s#symbol=}"
  prog="$ziel"
  [ -d "$ziel" ] && prog="$ziel/$hash.bin"
  case "$prog" in */*) ;; *) prog="./$prog" ;; esac
  if [ ! -x "$prog" ]; then echo "# kein Programm fuer $hash" >> "$erg"; continue; fi
  roh="$erg.roh.$hash"
  taskset -c "$kern" "$prog" "$modus" < /dev/null > "$roh"
  echo "# sha256 $hash programm: $(sha256sum "$prog" | cut -d' ' -f1)" >> "$erg"
  auswerten "$roh" "$hash" "$sym" | sed "s/\$/$korpus/" >> "$erg"
done
