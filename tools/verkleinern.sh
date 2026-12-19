#!/usr/bin/env bash
# tools/verkleinern.sh — #3495: fehlerhaftes Lyx-Programm auf den kleinsten Fall
# kuerzen, der DENSELBEN Fehler zeigt (Delta Debugging). Auch Compileroptionen
# und Eingabezeilen werden gekuerzt.
#
#   verkleinern.sh [Optionen] PROGRAMM.lyx
#   -m MODUS   eingebautes Urteil, "derselbe Fehler" heisst:
#                meldung  Compiler-rc und erste Fehlerzeile gleich (Vorgabe)
#                lauf     uebersetzt, Lauf-rc (!= 0) und erste stderr-Zeile gleich
#                ziele    dieselben Zellen (x86/arm64/riscv, -O0/-O2) weichen
#                         gleich ab (tests/differenz_bestand_test.sh --eins)
#   -p SKRIPT  eigenes Urteil: SKRIPT programm optionen eingabe; rc 0 = Fehler da
#   -s "OPT"   Compileroptionen (werden mitgekuerzt)
#   -e DATEI   Eingabe, je Zeile ein Wert, als stdin (wird mitgekuerzt)
#   -o AUS     Ergebnis (Vorgabe PROGRAMM.klein.lyx), dazu AUS.optionen/.eingabe
#   -t SEK     Zeitdeckel je Uebersetzung/Lauf (Vorgabe 30 meldung, 2 lauf, 10
#              ziele). Ein Haenger bleibt so ein Fehler (rc137) und wird gekuerzt.
#   -v KB      Speicherdeckel je Versuch (Vorgabe 4000000)
# Umgebung: LYXC (Vorgabe <repo>/lyxc).
#
# Gekuerzt wird in einem Temp-Verzeichnis; -I zeigt auf das des Originals.
# ziele urteilt nach der Mehrheit: sind alle drei Ziele gleich falsch, ist das
# kein Fehler -- dann -p mit der erwarteten Ausgabe.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export LYXC="${LYXC:-$ROOT/lyxc}"

# Signatur der eingebauten Urteile; leer = kein Fehler. Laeuft als Unterprozess,
# damit Zeit- und Speicherdeckel den ganzen Versuch umfassen.
if [ "${1:-}" = --signatur ]; then
  modus="$2"; prog="$3"; d="$(dirname "$prog")"
  mapfile -t opt < "$4"
  case "$modus" in
    ziele)
      DIFF_FRIST="$VERKL_FRIST" DIFF_FLAGS="-I $VERKL_INC ${opt[*]}" DIFF_EINGABE="$5" bash "$ROOT/tests/differenz_bestand_test.sh" --eins "$prog" |
        grep -oE 'uebersetzt auf keinem Ziel|(x86|arm64|riscv)-O[02]=(uebersetzt-nicht(\[[^]]*\])?|rc[0-9]+(\+stdout)?(\+stderr)?)' |
        sed -E 's/line [0-9]+/line/g' | tr '\n' ' ' ;;
    *)
      (cd "$d" && exec timeout -s KILL "$VERKL_FRIST" "$LYXC" --std-path="$ROOT" -I "$VERKL_INC" "${opt[@]}" "$prog" -o "$d/k.bin") >"$d/k.log" 2>&1
      rc=$?
      if [ "$modus" = meldung ]; then
        [ $rc = 0 ] || echo "rc$rc $(grep -ahiE -m1 'error|kann|Opcode' "$d/k.log" |
          sed -E "s|$prog|P|g; s/line [0-9]+/line/g; s/:[0-9]+:[0-9]+/:/g")"
      elif [ $rc = 0 ]; then
        (cd "$d" && exec timeout -s KILL "$VERKL_FRIST" "$d/k.bin" <"$5" >/dev/null 2>"$d/k.err") 2>/dev/null
        rc=$?
        [ $rc = 0 ] || echo "rc$rc $(head -n1 "$d/k.err")"
      fi ;;
  esac
  exit 0
fi

usage() { sed -n '2,/^ROOT=/p' "$0" | grep '^#' >&2; exit 2; }
MODUS=meldung; PRUEF=""; OPT=""; EIN=""; AUS=""; FRIST=""; MEM=4000000
while getopts "m:p:s:e:o:t:v:" o; do
  case "$o" in m) MODUS="$OPTARG";; p) PRUEF="$(realpath "$OPTARG")";; s) OPT="$OPTARG";;
               e) EIN="$OPTARG";; o) AUS="$OPTARG";; t) FRIST="$OPTARG";; v) MEM="$OPTARG";; *) usage;; esac
done
shift $((OPTIND-1))
[ $# = 1 ] && [ -f "$1" ] || usage
case "$MODUS" in meldung|lauf|ziele) ;; *) usage ;; esac
AUS="${AUS:-${1%.lyx}.klein.lyx}"
if [ -z "$FRIST" ]; then case "$MODUS" in lauf) FRIST=2 ;; ziele) FRIST=10 ;; *) FRIST=30 ;; esac; fi
export VERKL_FRIST="$FRIST"
# Deckel um den ganzen Versuch: ziele faehrt sechs Zellen samt Uebersetzung.
AUSSEN=$((FRIST * 2 + 5)); [ "$MODUS" = ziele ] && AUSSEN=$((FRIST * 6 + 120))
export VERKL_INC="$(cd "$(dirname "$1")" && pwd)"

D="$(mktemp -d)"; trap 'rm -rf "$D"' EXIT
cp "$1" "$D/cur.lyx"
: > "$D/cur.opt"; for w in $OPT; do echo "$w" >> "$D/cur.opt"; done
if [ -n "$EIN" ]; then cp "$EIN" "$D/cur.ein" || exit 2; else : > "$D/cur.ein"; fi

# core=1: die einzige Grenze, bei der der Kern auch eine core_pattern-Pipe
# (systemd-coredump) auslaesst; sonst kostet jeder Absturz Sekunden.
# Unter "ulimit -c 0" (harte Grenze) darf prlimit nicht anheben und braeche jeden Lauf ab.
KERN="prlimit --core=1"; [ "$(ulimit -H -c)" != 0 ] || KERN=
gedeckelt() { (ulimit -v "$MEM"; exec $KERN timeout -s KILL "$AUSSEN" "$@") 2>/dev/null; }
signatur() { gedeckelt bash "$ROOT/tools/verkleinern.sh" --signatur "$MODUS" "$D/k.lyx" "$D/k.opt" "$D/k.ein" </dev/null; }
urteil() {
  if [ -n "$PRUEF" ]; then gedeckelt "$PRUEF" "$D/k.lyx" "$D/k.opt" "$D/k.ein" >/dev/null </dev/null
  else [ "$(signatur)" = "$SOLL" ]; fi
}
VERSUCHE=0
declare -A NEIN=()
# versuche ART KANDIDAT — ART lyx|opt|ein; uebernimmt den Kandidaten, wenn der
# Fehler bleibt.
versuche() {
  cp "$D/cur.lyx" "$D/k.lyx"; cp "$D/cur.opt" "$D/k.opt"; cp "$D/cur.ein" "$D/k.ein"
  cp "$2" "$D/k.$1"
  # Schon Verworfenes nicht erneut fahren: Haenger kosten die volle Frist.
  local schluessel="$(<"$D/k.lyx")|$(<"$D/k.opt")|$(<"$D/k.ein")"
  [ -z "${NEIN[$schluessel]:-}" ] || return 1
  VERSUCHE=$((VERSUCHE+1))
  urteil || { NEIN[$schluessel]=1; return 1; }
  cp "$2" "$D/cur.$1"; GEAENDERT=1
}
# Ohne Unterprozess: steht in jeder Schleifenbedingung. -> $N
zeilen_von() { local z; mapfile -t z < "$D/cur.$1"; N=${#z[@]}; }

# Zeilenbloecke streichen, Blockgroesse halbierend.
ddmin() {
  local art=$1 n stueck i
  zeilen_von $art; n=$N
  for ((stueck = (n+1)/2; stueck >= 1; stueck /= 2)); do
    i=1
    while zeilen_von $art; [ $i -le $N ]; do
      sed "$i,$((i+stueck-1))d" "$D/cur.$art" > "$D/neu"
      versuche $art "$D/neu" || i=$((i+stueck))
    done
  done
}
# Ganze Klammerbloecke (Deklarationen, if/while) streichen oder nur die Huelle
# entfernen. Aeussere stehen vor den inneren.
bloecke() {
  local i=1 j z
  while mapfile -t z < "$D/cur.lyx"; [ $i -le ${#z[@]} ]; do
    [[ ${z[i-1]} == *\{* ]] || { i=$((i+1)); continue; }
    j=$(awk -v s=$i 'NR<s{next} { z=$0; gsub(/"([^"\\]|\\.)*"|'\''([^'\''\\]|\\.)*'\''|\/\/.*/,"",z)
          t += gsub(/\{/,"{",z) - gsub(/\}/,"}",z) }
          NR==s && t<=0 {exit} NR>s && t<=0 {print NR; exit}' "$D/cur.lyx")
    if [ -n "$j" ]; then
      sed "$i,${j}d" "$D/cur.lyx" > "$D/neu"
      versuche lyx "$D/neu" && continue
      sed "${j}d;${i}d" "$D/cur.lyx" > "$D/neu"
      versuche lyx "$D/neu" && continue
    fi
    i=$((i+1))
  done
}
# Ausdruecke: Operation durch einen Operanden, Klammern weg, rechte Seite -> 0.
ATOM='[A-Za-z0-9_.]+(\[[A-Za-z0-9_]+\])?'
OPER='(==|!=|<=|>=|&&|\|\||<<|>>|[-+*/%&|^<>])'
ausdruecke() {
  local z=1 alt teil neu alle
  while mapfile -t alle < "$D/cur.lyx"; [ $z -le ${#alle[@]} ]; do
    alt="${alle[z-1]}"
    [[ $alt =~ [-+*/%\&|^\<\>=\(]|return ]] || { z=$((z+1)); continue; }
    while IFS=$'\t' read -r teil neu; do
      [ -n "$teil" ] && [ "$teil" != "$neu" ] && [[ "$alt" == *"$teil"* ]] || continue
      { head -n $((z-1)) "$D/cur.lyx"; printf '%s\n' "${alt/"$teil"/"$neu"}"; tail -n +$((z+1)) "$D/cur.lyx"; } > "$D/neu"
      versuche lyx "$D/neu" && alt="${alt/"$teil"/"$neu"}"
    done < <(
      grep -oE "$ATOM $OPER $ATOM" <<<"$alt" | while IFS= read -r t; do
        printf '%s\t%s\n%s\t%s\n' "$t" "${t%% *}" "$t" "${t##* }"; done
      grep -oE "\($ATOM\)" <<<"$alt" | while IFS= read -r t; do
        n="${t#(}"; printf '%s\t%s\n' "$t" "${n%)}"; done
      sed -nE 's/.*(:=|\breturn) ([^;]+);.*/\2/p' <<<"$alt" | while IFS= read -r t; do
        printf '%s\t0\n' "$t"; done
    )
    z=$((z+1))
  done
}
# Hinter { ; } umbrechen (nicht in Zeichenketten/Kommentaren): eine Anweisung je
# Zeile, sonst kennt ddmin nur die ganze Zeile.
umbrechen() {
  awk '{ o=""; q=""; n=length($0)
    for (i=1;i<=n;i++) { c=substr($0,i,1); o=o c
      if (q!="") { if (c=="\\") { o=o substr($0,++i,1) } else if (c==q) q="" }
      else if (c=="\"" || c=="\047") q=c
      else if (substr($0,i,2)=="//") { o=o substr($0,i+1); break }
      else if ((c=="{" || c==";" || c=="}") && i<n) { print o; o="" } }
    print o }' "$D/cur.lyx" > "$D/neu"
}

if [ -z "$PRUEF" ]; then
  cp "$D/cur.lyx" "$D/k.lyx"; cp "$D/cur.opt" "$D/k.opt"; cp "$D/cur.ein" "$D/k.ein"
  SOLL="$(signatur)"
  [ -n "$SOLL" ] || { echo "verkleinern: $1 zeigt im Modus $MODUS keinen Fehler" >&2; exit 1; }
  echo "verkleinern: Fehler = $SOLL" >&2
else
  cp "$D/cur.lyx" "$D/k.lyx"; cp "$D/cur.opt" "$D/k.opt"; cp "$D/cur.ein" "$D/k.ein"
  urteil || { echo "verkleinern: $PRUEF meldet den Fehler schon beim Original nicht" >&2; exit 1; }
fi

VORHER=$(zeilen_von lyx)
umbrechen; versuche lyx "$D/neu"
GEAENDERT=1
while [ $GEAENDERT = 1 ]; do
  GEAENDERT=0
  bloecke; ddmin lyx; ausdruecke; ddmin opt; ddmin ein
done
cp "$D/cur.lyx" "$AUS"
[ -z "$OPT" ] || cp "$D/cur.opt" "$AUS.optionen"
[ -z "$EIN" ] || cp "$D/cur.ein" "$AUS.eingabe"
echo "verkleinern: $VORHER -> $(wc -l < "$AUS") Zeilen nach $VERSUCHE Versuchen: $AUS" >&2
