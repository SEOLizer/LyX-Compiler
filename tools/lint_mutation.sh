#!/usr/bin/env bash
# tools/lint_mutation.sh — #3409: Mutationstest am Linter (src/frontend/linter.lyx).
#
# Frage: merkt ein Test es, wenn der Linter sich aendert? Je Mutant wird EINE
# Stelle von linter.lyx verandert, der Compiler damit neu gebaut (Selbstbau von
# src/lyxc.lyx, ~3 s) und die Testliste gefahren. GETOETET = mindestens ein
# Test endet mit rc != 0 (die Grundlinie ist ueberall rc 0), ein Zeitlimit
# zaehlt ebenfalls. UNGUELTIG = der Mutant uebersetzt nicht (kein Urteil, nicht
# im Nenner). Alles passiert in KOPIEN unter $OUT; der Baum wird nicht
# beschrieben.
#
# Operatoren (je Vorkommen ein Mutant):
#   OFF   lnt_warn meldet den Code N nicht mehr (je Code)
#   SDL   eine Besuchs-/Markier-Anweisung (self.lnt_...(...);) entfaellt
#   LIN   Zeile der Meldung = 0
#   LEN   Meldungslaenge - 1 (Text abgeschnitten)
#   ROR   Vergleich getauscht (== != < <= > >=) in if/while
#   COR   && <-> || in Bedingungen (nicht in Zeichenketten)
#   NUM   Grenzwerte 60 und 15 um +-1
#
# Aufruf:
#   tools/lint_mutation.sh [-l linter.lyx] [-t "test1.sh test2.sh"] [-j N] [-o dir]
#                          [-n max] [-s start] [-r ergebnis.tsv] [-w]
#     -l  zu mutierende Datei           (Default: src/frontend/linter.lyx)
#     -t  Tests, Leerzeichen getrennt, in dieser Reihenfolge; der erste rote
#         beendet den Mutanten (Default: alle Linter-Tests samt Sonden)
#     -j  parallele Arbeiter            (Default: 4)
#     -o  Ausgabeverzeichnis            (Default: $TMPDIR/lint_mutation)
#     -n  hoechstens n Mutanten, -s ab Nummer s (zum Ausprobieren)
#     -r  nur die Ueberlebenden eines frueheren Laufs erneut fahren (gleicher Linter
#         und gleiche Mutantennummern; nach neuen Tests, ohne alles zu wiederholen)
#     -w  nur die Mutantenliste schreiben, nichts bauen
# Umgebung: HOST = Compiler, der die Kopien baut (Default: ./lyxc).
#
# Ausgabe: $OUT/mutanten.tsv (Nr, Operator, Zeile, Aenderung),
#          $OUT/ergebnis.tsv (Nr, Operator, Zeile, Urteil, toetender Test),
#          Zusammenfassung je Operator und je Code am Ende. Die Ueberlebenden
#          bleiben von Hand zu sichten: gleichwertige Mutanten (`<` -> `<=` auf
#          einer Grenze, die nie vorkommt) sind NICHT aussortiert, die Quote ist
#          darum eine Untergrenze.
#
# Nicht Teil von `make test` (Laufzeit, Kopien des Baums). Kein rm -rf: die
# Arbeitsverzeichnisse unter $OUT werden wiederverwendet.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LINTER="src/frontend/linter.lyx"
TESTS="tests/lint_output_test.sh tests/linter_klassenmethoden_2958_test.sh tests/linter_schalter_2946_2947_test.sh tests/diagnose_hinweise_2948_test.sh tests/linter_golden_3409_test.sh tests/linter_knotenabdeckung_3406_test.sh tests/linter_ln2b_golden_test.sh tests/linter_grenzen_3437_test.sh tests/linter_konfiguration_3403_test.sh tests/linter_reste_3443_test.sh tests/linter_sonden_3458_test.sh"
J=4; OUT="${TMPDIR:-/tmp}/lint_mutation"; MAXN=999999; START=1; NURLISTE=0; REST=""
while getopts "l:t:j:o:n:s:r:w" o; do
  case "$o" in l) LINTER="$OPTARG";; t) TESTS="$OPTARG";; j) J="$OPTARG";; o) OUT="$OPTARG";;
               n) MAXN="$OPTARG";; s) START="$OPTARG";; r) REST="$OPTARG";; w) NURLISTE=1;; *) exit 2;; esac
done
HOST="${HOST:-$ROOT/lyxc}"
case "$LINTER" in /*) ;; *) LINTER="$PWD/$LINTER";; esac
[ -f "$LINTER" ] || { echo "kein Linter: $LINTER" >&2; exit 2; }
[ -x "$HOST" ] || { echo "kein Compiler: $HOST" >&2; exit 2; }
mkdir -p "$OUT" || exit 2

# --------------------------------------------------------------- Mutanten
# Ausgabe je Mutant: Operator <TAB> Zeile <TAB> Beschreibung <TAB> Ersatzzeile
# (Zeilenumbruch im Ersatz als @@NL@@). Zeilen mit Kommentar-Anfang und solche
# in der Kopfzeilen-Tabelle werden nicht mutiert.
gen() {
  awk '
  function emit(op, ln, desc, rep) { printf "%s\t%d\t%s\t%s\n", op, ln, desc, rep }
  function ersetze_nte(s, tok, neu, n,    i, cnt, pos, out, rest) {
    # n-tes Vorkommen von tok in s durch neu ersetzen
    cnt = 0; out = ""; rest = s
    while ((pos = index(rest, tok)) > 0) {
      cnt++
      if (cnt == n) return out substr(rest, 1, pos - 1) neu substr(rest, pos + length(tok))
      out = out substr(rest, 1, pos + length(tok) - 1)
      rest = substr(rest, pos + length(tok))
    }
    return s
  }
  function zaehle(s, tok,   c, pos, rest) {
    c = 0; rest = s
    while ((pos = index(rest, tok)) > 0) { c++; rest = substr(rest, pos + length(tok)) }
    return c
  }
  { z[NR] = $0 }
  END {
    codes = "1 2 3 4 5 6 7 8 9 10 12 13 14 17 18 31 32 33 34 35 36 37 38 39 40"
    ncodes = split(codes, cl, " ")
    for (i = 1; i <= NR; i++) {
      line = z[i]
      if (line ~ /^[ \t]*\/\//) continue
      # OFF: einmal, hinter dem Kopf von lnt_warn
      if (line ~ /fn lnt_warn\(code: int64, msg: pchar/) {
        for (k = 1; k <= ncodes; k++)
          emit("OFF", i, "W" cl[k] " abgeschaltet", line "@@NL@@    if (code == " cl[k] ") { return; }")
      }
      # LIN / LEN auf Meldestellen (lnt_warn mit Literal-Text)
      if (line ~ /self\.lnt_warn\([0-9]+, "/ || line ~ /self\.lnt_w(Text|Name)\([0-9]+, "/) {   # lnt_wText/lnt_wName: #3400..#3408
        if (match(line, /, [A-Za-z_.()0-9]+\);[ \t]*$/)) {
          emit("LIN", i, "Zeile der Meldung = 0", substr(line, 1, RSTART - 1) ", 0);")
        }
        if (match(line, /", [0-9]+, /)) {
          n = substr(line, RSTART + 3, RLENGTH - 5) + 0
          emit("LEN", i, "Meldungslaenge " n " -> " (n - 1), substr(line, 1, RSTART + 2) (n - 1) ", " substr(line, RSTART + RLENGTH))
        }
      }
      # SDL: ganze Anweisung entfaellt
      if (line ~ /^[ \t]+self\.lnt_[A-Za-z0-9_]+\(.*\);[ \t]*$/ &&
          line !~ /lnt_warn/ && line !~ /lnt_writeInt/ && line !~ /return/) {
        emit("SDL", i, "Aufruf entfaellt", "")
      }
      # ROR / COR / NUM nur in Bedingungen
      if (line ~ /(^|[ \t}])(if|while)[ (]/ || line ~ /^[ \t]+(\|\||&&)/) {
        if (line ~ /"/) continue    # Operator moeglicherweise in einer Zeichenkette
        nr = split("== != < <= > >= ", dummy, " ")
        split("== != < <= > >=", op, " ")
        split("!= == <= < >= >", tg, " ")
        for (k = 1; k <= 6; k++) {
          t = " " op[k] " "; c = zaehle(line, t)
          for (n = 1; n <= c; n++)
            emit("ROR", i, op[k] " -> " tg[k] " (" n ")", ersetze_nte(line, t, " " tg[k] " ", n))
        }
        t = " && "; c = zaehle(line, t)
        for (n = 1; n <= c; n++) emit("COR", i, "&& -> || (" n ")", ersetze_nte(line, t, " || ", n))
        t = " || "; c = zaehle(line, t)
        for (n = 1; n <= c; n++) emit("COR", i, "|| -> && (" n ")", ersetze_nte(line, t, " && ", n))
        if (line ~ /> 60\)/ || line ~ /> 15\)/) {
          v = (line ~ /> 60\)/) ? 60 : 15
          emit("NUM", i, "Grenze " v " -> " (v + 1), ersetze_nte(line, "> " v ")", "> " (v + 1) ")", 1))
          emit("NUM", i, "Grenze " v " -> " (v - 1), ersetze_nte(line, "> " v ")", "> " (v - 1) ")", 1))
        }
      }
    }
  }' "$LINTER"
}

gen | awk -F'\t' '{ printf "%d\t%s\t%d\t%s\t%s\n", NR, $1, $2, $3, $4 }' > "$OUT/mutanten.tsv"
N=$(wc -l < "$OUT/mutanten.tsv" | tr -d ' ')
echo "Mutanten: $N  (Linter: $LINTER)"
cut -f2 "$OUT/mutanten.tsv" | sort | uniq -c | sed 's/^/  /'
[ "$NURLISTE" = 1 ] && exit 0

# --------------------------------------------------------------- Arbeiter
bereite_vor() {   # Arbeitsverzeichnis $1 mit Kopie von src/
  local w="$OUT/w$1"
  mkdir -p "$w"
  [ -d "$w/src" ] || cp -r "$ROOT/src" "$w/"
}

# baut mit Linter-Datei $2 in Arbeitsverzeichnis $1 und liefert rc
baue() {
  local w="$OUT/w$1"
  cp "$2" "$w/src/frontend/linter.lyx"
  ( cd "$w" && ulimit -v 8000000 && timeout 300 "$HOST" src/lyxc.lyx -o lyxc.mut >/dev/null 2>&1 )
}

# fahre die Tests mit dem Compiler $1; Ausgabe: "" = alle gruen, sonst der erste rote
fahre_tests() {
  local lyxc="$1" t rc
  for t in $TESTS; do
    ( cd "$ROOT" && ulimit -v 8000000 && LYXC="$lyxc" timeout "${TEST_TIMEOUT:-60}" bash "$t" >/dev/null 2>&1 ); rc=$?
    if [ "$rc" -ne 0 ]; then echo "$(basename "$t") rc=$rc"; return 0; fi
  done
  return 0
}

arbeit() {   # arbeit <worker> <mutantenzeile...>
  local wk="$1" nr op ln desc rep
  while IFS=$'\t' read -r nr op ln desc rep; do
    local w="$OUT/w$wk" m="$OUT/w$wk/mutant.lyx"
    # Mutante erzeugen: Zeile ln ersetzen (rep leer = Zeile loeschen)
    REP="$rep" awk -v L="$ln" 'BEGIN { r = ENVIRON["REP"]; gsub(/@@NL@@/, "\n", r) }
      NR == L { if (r != "") print r; next } { print }' "$LINTER" > "$m"
    if ! baue "$wk" "$m"; then
      printf '%s\t%s\t%s\t%s\tUNGUELTIG\t-\n' "$nr" "$op" "$ln" "$desc"
      continue
    fi
    local erg; erg="$(fahre_tests "$w/lyxc.mut")"
    if [ -n "$erg" ]; then printf '%s\t%s\t%s\t%s\tGETOETET\t%s\n' "$nr" "$op" "$ln" "$desc" "$erg"
    else printf '%s\t%s\t%s\t%s\tUEBERLEBT\t-\n' "$nr" "$op" "$ln" "$desc"; fi
  done
}

# Grundlinie: der unveraenderte Linter muss alle Tests bestehen, sonst ist jedes Urteil wertlos
bereite_vor 0
baue 0 "$LINTER" || { echo "Grundlinie baut nicht" >&2; exit 1; }
g="$(fahre_tests "$OUT/w0/lyxc.mut")"
if [ -n "$g" ]; then echo "Grundlinie ROT: $g -- Abbruch (kein Urteil moeglich)" >&2; exit 1; fi
echo "Grundlinie gruen ($(echo $TESTS | wc -w) Tests)"

awk -F'\t' -v s="$START" -v n="$MAXN" '$1 >= s && $1 < s + n' "$OUT/mutanten.tsv" > "$OUT/auswahl.tsv"
if [ -n "$REST" ]; then   # nur die Ueberlebenden des frueheren Laufs
  awk -F'\t' 'NR == FNR { if ($5 == "UEBERLEBT") u[$1] = 1; next } ($1 in u)' "$REST" "$OUT/auswahl.tsv" > "$OUT/auswahl.r" \
    && mv "$OUT/auswahl.r" "$OUT/auswahl.tsv"
fi
: > "$OUT/ergebnis.tsv"
for ((k = 0; k < J; k++)); do
  bereite_vor "$k"
  awk -v k="$k" -v j="$J" 'NR % j == k' "$OUT/auswahl.tsv" > "$OUT/auswahl.$k"
  ( arbeit "$k" < "$OUT/auswahl.$k" > "$OUT/ergebnis.$k" ) &
done
wait
cat "$OUT"/ergebnis.[0-9]* | sort -n > "$OUT/ergebnis.tsv"

# --------------------------------------------------------------- Auswertung
echo
echo "== Ergebnis ($OUT/ergebnis.tsv)"
awk -F'\t' '
  { n[$2]++; if ($5 == "UNGUELTIG") ung[$2]++; else if ($5 == "GETOETET") tot[$2]++; else ueb[$2]++
    G++; if ($5 == "GETOETET") T++; if ($5 == "UNGUELTIG") U++ }
  END {
    printf "%-5s %8s %8s %9s\n", "Op", "getoetet", "ueberlebt", "ungueltig"
    for (o in n) printf "%-5s %8d %8d %9d\n", o, tot[o], ueb[o], ung[o]
    gueltig = G - U
    printf "\nGESAMT: %d von %d getoetet (%.1f %%), %d ungueltig (nicht im Nenner)\n", T, gueltig, (gueltig ? 100 * T / gueltig : 0), U
  }' "$OUT/ergebnis.tsv"
echo
echo "== toetende Tests"
awk -F'\t' '$5 == "GETOETET" { split($6, a, " "); c[a[1]]++ } END { for (t in c) printf "%6d  %s\n", c[t], t }' "$OUT/ergebnis.tsv" | sort -rn
