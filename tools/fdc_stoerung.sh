#!/usr/bin/env bash
# tools/fdc_stoerung.sh — #3780: Stoerungsversuche aus einer Testbeschreibung.
#
# Aufruf: fdc_stoerung.sh <vertrag.fdc> <kandidat> [zeitgrenze_s]
# Der Vertrag braucht `timeout ... bound <g>` und `global <g>: <typ> [lo .. hi]`.
# Die Grenzwerte lo, lo+1, hi ergeben je Versuche mit rechtzeitiger, spaeter und
# fehlender Antwort, Grenzwechsel im Vorgang und beschaedigten Kopien der Grenze.
# Erst Modell bzw. Simulator; einen Pruefstand kennt das Werkzeug nicht.
#
# Kandidat: <kandidat> <ereignis>...   S<id> Start, R<id> Antwort, G<n> Grenze,
#   T Takt, X<stelle><kopie> Kopie 0..2 an Stelle 1 (vor dem Takt) oder 2 (vor
#   der Ausgabe) beschaedigen (X<stelle>3 = zwei Kopien).
# Ausgabe in einer Zeile: N<stelle> Stoerstelle erreicht, C Pruefung gelaufen,
#   D Abweichung erkannt, A<takt> Alarm (externe Wirkung), Z<name> Folgezustand.
#
# Je Versuch eine JSON-Zeile. Klassen: toleriert, erkannt_behandelt,
# erkannt_falsch, unerkannt_falsch, abbruch, nicht_auswertbar.
# Exit 0: nur toleriert/erkannt_behandelt/nicht erreichte Stellen 0;
# 1: mindestens eine andere Klasse; 2: Aufruffehler.
set -u
export LC_ALL=C
[ $# -ge 2 ] && [ -r "$1" ] && [ -x "$2" ] || { echo "Aufruf: $0 <vertrag.fdc> <kandidat> [zeitgrenze_s]" >&2; exit 2; }
V="$1"; K="$2"; FRIST="${3:-2}"
g="$(awk '$1=="timeout"{for(i=1;i<NF;i++) if($i=="bound") print $(i+1)}' "$V")"
read -r lo hi < <(awk -v g="$g:" '$1=="global" && $2==g { if (match($0,/\[[0-9]+ *\.\. *[0-9]+\]/)) { s=substr($0,RSTART+1,RLENGTH-2); split(s,a,/ *\.\. */); print a[1], a[2] } }' "$V")
[ -n "${g:-}" ] && [ -n "${hi:-}" ] && [ "$lo" -ge 1 ] || { echo "Vertrag ohne timeout/bound mit Bereich ab 1" >&2; exit 2; }
version="$(sha256sum < "$K" | cut -d' ' -f1)"

# Sollverhalten (Konzept 4.3): Alarmtakte der Folge ohne Stoerungen.
soll() {
  awk 'BEGIN { for (i = 1; i < ARGC; i++) { e = ARGV[i]; k = substr(e,1,1); v = substr(e,2) + 0
      if (k == "S" && !an) { an = 1; alter = 0; id = v; gemeldet = 0 }
      else if (k == "R" && an && v == id) { an = 0 }
      else if (k == "G") { grenze = v }
      else if (k == "T") { takt++; if (an) { alter++; if (alter >= grenze && !gemeldet) { printf "A%d ", takt; gemeldet = 1 } } }
    } }' "$@"
}
takte() { local i; for ((i = 0; i < $1; i++)); do printf 'T '; done; }

N=0; SCHLECHT=0
# versuch <stoerstelle> <ereignis>...
versuch() {
  local stelle="$1"; shift
  local erwartet ist rc klasse alarme d=0 ok_pruefung=1 reicht=1 t
  N=$((N+1))
  erwartet="$(soll "$@")"
  case "$stelle" in *3) erwartet="Zsicher ";; esac   # zwei Kopien: definierte Reaktion
  ist="$(timeout "$FRIST" "$K" "$@" 2>/dev/null)"; rc=$?
  alarme=""; local geprueft=0 gelaufen=0
  for t in $ist; do
    case "$t" in
      C) geprueft=1; gelaufen=1 ;;
      D) [ $geprueft -eq 1 ] && d=1 ;;          # ohne gelaufene Pruefung keine Erkennung
      A*) [ $geprueft -eq 1 ] || ok_pruefung=0; geprueft=0; alarme="$alarme$t " ;;
      Z*) alarme="$alarme$t " ;;
    esac
  done
  if [ "$stelle" != "-" ]; then case " $ist " in *" N${stelle%?} "*) ;; *) reicht=0 ;; esac; fi
  if [ $rc -ne 0 ]; then klasse=abbruch
  elif [ $reicht -eq 0 ] || [ $gelaufen -eq 0 ]; then klasse=nicht_auswertbar   # nie gelaufene Pruefung zaehlt nicht
  elif [ "$alarme" = "$erwartet" ] && [ $ok_pruefung -eq 1 ]; then
    if [ $d -eq 1 ]; then klasse=erkannt_behandelt; else klasse=toleriert; fi
  elif [ $d -eq 1 ]; then klasse=erkannt_falsch
  else klasse=unerkannt_falsch; fi
  case "$klasse" in toleriert|erkannt_behandelt) ;; *) SCHLECHT=$((SCHLECHT+1)) ;; esac
  printf '{"versuch":%d,"version":"%s","ausgang":"frei","stoerstelle":"%s","folge":"%s","soll":"%s","ist":"%s","rc":%d,"zeitgrenze_s":%s,"klasse":"%s"}\n' \
    "$N" "$version" "$stelle" "$*" "${erwartet% }" "$ist" "$rc" "$FRIST" "$klasse"
}

for n in $lo $((lo+1)) $hi; do
  [ $n -gt 1 ] && versuch - "G$n" S1 $(takte $((n-1))) R1 T T   # rechtzeitige Antwort (bei Grenze 1 laeuft nichts)
  versuch - "G$n" S1 $(takte $((n+2))) R1 T                   # spaete Antwort
  versuch - "G$n" S1 $(takte $((hi+2)))                       # fehlende Antwort
  versuch - "G$n" S1 R2 $(takte $((n+1)))                     # fremde Antwort
  versuch - "G$hi" S1 $(takte $((n-1))) "G$lo" $(takte 2)     # Grenzwechsel im Vorgang
  for kopie in 0 1 2; do
    versuch "1$kopie" "G$n" S1 "X1$kopie" $(takte $((n+1)))   # Kopie vor dem Takt
    versuch "2$kopie" "G$n" S1 "X2$kopie" $(takte $((n+1)))   # Kopie vor der Ausgabe
  done
  versuch 13 "G$n" S1 X13 $(takte $((n+1)))                   # zwei Kopien
done
echo "$N Versuche, $SCHLECHT ausserhalb toleriert/erkannt_behandelt" >&2
[ $SCHLECHT -eq 0 ]
