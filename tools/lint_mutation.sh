#!/usr/bin/env bash
# tools/lint_mutation.sh — Mutationstest: #3409 am Linter, #3504 am Compiler.
#
# #3504: -l darf jede Datei unter src/ sein. Zusaetzliche Operatoren, Klasse
# "ohne Wirkung" (Korpus bytegleich auf x86-64, arm64, riscv) und getrennte
# Zaehlung fuer Selbstbau und Fixpunkt. Ohne -l gilt unveraendert der Linter.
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
# #3504:
#   ARI   + <-> -
#   RET   return <Ausdruck>; -> return 0;
#   CHK   Aufruf einer Pruefung (sema-Fehler oder Laufzeitpruefung) entfaellt
#         (Muster: Umgebung CHK_RE)
#   BED   Bedingung eines if fest falsch / fest wahr (Optimierungsbedingung)
#   HAND  von Hand vorgegeben (-m)
# OFF/LIN/LEN/SDL/NUM gibt es nur am Linter.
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
#     -r  alles nicht Getoetete eines frueheren Laufs erneut fahren (gleicher Linter
#         und gleiche Mutantennummern; nach neuen Tests, ohne alles zu wiederholen)
#     -w  nur die Mutantenliste schreiben, nichts bauen
#     -f  nur diese Funktionen (Leerzeichen getrennt); Zeilenbereiche werden genannt
#     -O  nur diese Operatoren          (Default: Linter wie oben ohne die #3504-
#         Operatoren; sonst ROR COR ARI RET CHK BED)
#     -m  Datei mit Handmutanten: je Zeile alt<TAB>neu (erstes Vorkommen von alt)
#     -c  Korpus fuer "ohne Wirkung": .lyx-Dateien und Verzeichnisse
#         (Default ausserhalb des Linters: tests/differenz tests/mutation_korpus)
#     -S  Selbstbau/Fixpunkt der Ueberlebenden NICHT pruefen
# Umgebung: HOST = Compiler, der die Kopien baut (Default: ./lyxc).
#
# Klassen: UNGUELTIG / GETOETET (ein Test) / SELBSTBAU / FIXPUNKT (nur dort
# bemerkt, getrennt gezaehlt) / OHNE_WIRKUNG / UEBERLEBT. Die Korpus- und
# Selbstbaupruefung laeuft nur fuer Mutanten, die alle Tests bestehen; eine
# getoetete Mutante hat damit per Definition Wirkung.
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
TESTS_LINT="tests/lint_output_test.sh tests/linter_klassenmethoden_2958_test.sh tests/linter_schalter_2946_2947_test.sh tests/diagnose_hinweise_2948_test.sh tests/linter_golden_3409_test.sh tests/linter_knotenabdeckung_3406_test.sh tests/linter_ln2b_golden_test.sh tests/linter_grenzen_3437_test.sh tests/linter_konfiguration_3403_test.sh tests/linter_reste_3443_test.sh tests/linter_sonden_3458_test.sh"
TESTS=""; FUNKS=""; OPS=""; HAND=""; KORPUS=""; SELBST=1
J=4; OUT="${TMPDIR:-/tmp}/lint_mutation"; MAXN=999999; START=1; NURLISTE=0; REST=""
while getopts "l:t:j:o:n:s:r:f:O:m:c:Sw" o; do
  case "$o" in l) LINTER="$OPTARG";; t) TESTS="$OPTARG";; j) J="$OPTARG";; o) OUT="$OPTARG";;
               n) MAXN="$OPTARG";; s) START="$OPTARG";; r) REST="$OPTARG";; w) NURLISTE=1;;
               f) FUNKS="$OPTARG";; O) OPS="$OPTARG";; m) HAND="$OPTARG";; c) KORPUS="$OPTARG";;
               S) SELBST=0;; *) exit 2;; esac
done
HOST="${HOST:-$ROOT/lyxc}"
case "$LINTER" in /*) ;; *) LINTER="$PWD/$LINTER";; esac
[ -f "$LINTER" ] || { echo "kein Linter: $LINTER" >&2; exit 2; }
[ -x "$HOST" ] || { echo "kein Compiler: $HOST" >&2; exit 2; }
mkdir -p "$OUT" || exit 2
OUT="$(cd "$OUT" && pwd)"
LINTER="$(cd "$(dirname "$LINTER")" && pwd)/$(basename "$LINTER")"
# Pfad der mutierten Datei in der Kopie. Eine Datei ausserhalb von src/ gilt wie
# bisher als Fassung des Linters.
case "$LINTER" in "$ROOT"/src/*) REL="${LINTER#"$ROOT"/}";; *) REL=src/frontend/linter.lyx;; esac
IST_LINTER=0; [ "$REL" = src/frontend/linter.lyx ] && IST_LINTER=1

# Testauswahl je mutierter Datei, billigste zuerst (#3504)
if [ -z "$TESTS" ]; then
  t() { local x; for x in "$@"; do printf 'tests/%s_test.sh ' "$x"; done; }
  case "$REL" in
    src/frontend/linter.lyx) TESTS="$TESTS_LINT" ;;
    src/sema.lyx) TESTS="$(t at_if_ausdruecke_3504 arity_check sema_bereich_3530 sema_intbereich_3399 range_type konstanten_casts_3520 sema_checks type_check)" ;;
    src/codegen_x86.lyx) TESTS="$(t konstanten_operatoren_3504 faltung_erzeugnis_3504 nullpruefung_peekpoke_3504 konstanten_casts_3520 runtime_checks_reichweite_2956 bounds_check overflow_check_breiten_3211_2889 differenz)" ;;
    src/ir_lower.lyx) TESTS="$(t konstanten_operatoren_3504 konstanten_casts_3520 ir_faltbarer_zweig_2513 differenz)" ;;
    src/ir_optimize.lyx) TESTS="$(t div_konstante_2330 ir_faltbarer_zweig_2513 differenz)" ;;
    *) echo "keine Testauswahl fuer $REL -- mit -t angeben" >&2; exit 2 ;;
  esac
  # Rang nach gemessener Laufzeit, falls vorhanden (ungemessene zuletzt).
  if [ "$IST_LINTER" = 0 ] && [ -f "$ROOT/build/testzeiten.tsv" ]; then
    TESTS="$(for x in $TESTS; do awk -F'\t' -v t="$x" '$3 == t { ms = $1 } END { printf "%d %s\n", (ms == "" ? 999999999 : ms), t }' "$ROOT/build/testzeiten.tsv"; done | sort -s -n -k1,1 | cut -d' ' -f2 | tr '\n' ' ')"
  fi
fi
if [ -z "$OPS" ]; then
  if [ "$IST_LINTER" = 1 ]; then OPS="OFF SDL LIN LEN ROR COR NUM"; else OPS="ROR COR ARI RET CHK BED"; fi
fi
if [ -z "$KORPUS" ] && [ "$IST_LINTER" = 0 ]; then KORPUS="$ROOT/tests/differenz $ROOT/tests/mutation_korpus"; fi
[ "$IST_LINTER" = 1 ] && SELBST=0
# Frist je Test: differenz_test braucht Minuten, ein Linter-Test nicht.
[ -n "${TEST_TIMEOUT:-}" ] || TEST_TIMEOUT=$([ "$IST_LINTER" = 1 ] && echo 60 || echo 900)
CHK_RE="${CHK_RE:-(_error|_errorNode|_errorNodeName|_errType|_errBinop|_check[A-Za-z0-9_]*|_irVerlange|cg_emit[A-Za-z0-9]*Pr[u]?e?f[A-Za-z]*|cg_emit[A-Za-z]*Check|cg_[A-Za-z]*Pruefen)}"

# Zeilenbereiche der Funktionen (-f): "von:bis", Klammern ausserhalb von Text gezaehlt
BEREICHE=""
for fn in $FUNKS; do
  b="$(awk -v n="$fn" '
    !on && $0 ~ "^[ \t]*(pub )?fn " n "\\(" { s = NR; on = 1 }
    on { l = $0; gsub(/"([^"\\]|\\.)*"/, "", l); sub(/\/\/.*/, "", l)
         o = gsub(/[{]/, "", l); c = gsub(/[}]/, "", l); d += o - c; if (o) seen = 1
         if (seen && d <= 0) { print s ":" NR; exit } }' "$LINTER")"
  [ -n "$b" ] || { echo "keine Funktion $fn in $REL" >&2; exit 2; }
  echo "Bereich $fn: Zeilen $b"
  BEREICHE="$BEREICHE $b"
done

# --------------------------------------------------------------- Mutanten
# Ausgabe je Mutant: Operator <TAB> Zeile <TAB> Beschreibung <TAB> Ersatzzeile
# (Zeilenumbruch im Ersatz als @@NL@@). Zeilen mit Kommentar-Anfang und solche
# in der Kopfzeilen-Tabelle werden nicht mutiert.
gen() {
  awk -v CHK="$CHK_RE" '
  function emit(op, ln, desc, rep) { printf "%s\t%d\t%s\t%s\n", op, ln, desc, rep }
  # Zeile mit geschwaerzten Zeichenketten und ohne Kommentar (gleiche Positionen)
  function maske(s,   i, c, in_s, out) {
    out = ""; in_s = 0
    for (i = 1; i <= length(s); i++) {
      c = substr(s, i, 1)
      if (in_s) { if (c == "\\") { out = out "__"; i++; continue } if (c == "\"") in_s = 0; out = out "_"; continue }
      if (c == "\"" || c == "\047") { if (c == "\"") { in_s = 1; out = out "_"; continue } }
      if (c == "/" && substr(s, i + 1, 1) == "/") break
      out = out c
    }
    return out
  }
  # Position der Klammer, die die bei p geoeffnete schliesst (0 = nicht in dieser Zeile)
  function zu(m, p,   i, d, c) {
    d = 0
    for (i = p; i <= length(m); i++) {
      c = substr(m, i, 1)
      if (c == "(") d++
      else if (c == ")") { d--; if (d == 0) return i }
    }
    return 0
  }
  function neu3504(line, i,   m, p, q, r, pre, n, t, neu, k, e) {
    m = maske(line)
    # ARI
    n = 0
    for (p = 1; p <= length(m) - 2; p++) {
      t = substr(m, p, 3)
      if (t == " + " || t == " - ") {
        n++; neu = (t == " + ") ? " - " : " + "
        emit("ARI", i, substr(t, 2, 1) " -> " substr(neu, 2, 1) " (" n ")", substr(line, 1, p - 1) neu substr(line, p + 3))
      }
    }
    # RET
    p = 1; n = 0
    while (match(substr(m, p), /(^|[ \t{])return [^;]+;/)) {
      q = p + RSTART - 1; e = q + RLENGTH - 1
      if (substr(m, q, 1) != "r") q++
      n++
      if (substr(line, q, e - q + 1) != "return 0;")
        emit("RET", i, "Rueckgabe -> 0 (" n ")", substr(line, 1, q - 1) "return 0;" substr(line, e + 1))
      p = e + 1
    }
    # CHK: ganze Aufrufanweisung
    if (match(m, "(self[.])?" CHK "[(]") && substr(m, 1, RSTART - 1) !~ /(fn |:=|return |if[ (]*$)[ \t]*$/ && m !~ /^[ \t]*(pub )?fn /) {
      p = RSTART; q = zu(m, p + RLENGTH - 1)
      if (q > 0 && substr(m, q + 1, 1) == ";")
        emit("CHK", i, "Pruefung " substr(line, p, RLENGTH - 1) " entfaellt", substr(line, 1, p - 1) substr(line, q + 2))
    }
    # BED
    p = 0; q = 0
    if (match(m, /(^|[ \t}])if[ ]*[(]/)) {
      p = RSTART + RLENGTH - 1; q = zu(m, p); r = q + 1; p++; q--
    } else if (match(m, /(^|[ \t}])if /) && index(substr(m, RSTART + RLENGTH), " {") > 0) {
      p = RSTART + RLENGTH; q = p + index(substr(m, p), " {") - 2
    }
    if (p > 0 && q >= p) {
      emit("BED", i, "Bedingung fest falsch", substr(line, 1, p - 1) "1 == 0" substr(line, q + 1))
      emit("BED", i, "Bedingung fest wahr", substr(line, 1, p - 1) "0 == 0" substr(line, q + 1))
    }
  }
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
      neu3504(line, i)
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

# Handmutanten: alt<TAB>neu, erstes Vorkommen (mit -f: erstes in diesen Funktionen)
hand() {
  local alt neu ln
  while IFS=$'\t' read -r alt neu || [ -n "$alt" ]; do
    [ -n "$alt" ] || continue
    ln="$(ALT="$alt" awk -v b="$BEREICHE" 'BEGIN { nb = split(b, bb, " ") }
      { ok = !nb; for (i = 1; i <= nb; i++) { split(bb[i], r, ":"); if (NR >= r[1] + 0 && NR <= r[2] + 0) ok = 1 } }
      ok && index($0, ENVIRON["ALT"]) { print NR; exit }' "$LINTER")"
    [ -n "$ln" ] || { echo "Handmutant nicht gefunden: $alt" >&2; return 1; }
    ALT="$alt" NEU="$neu" awk -v L="$ln" 'NR == L { p = index($0, ENVIRON["ALT"])
      printf "HAND\t%d\t%s -> %s\t%s%s%s\n", NR, ENVIRON["ALT"], ENVIRON["NEU"], substr($0, 1, p - 1), ENVIRON["NEU"], substr($0, p + length(ENVIRON["ALT"])); exit }' "$LINTER"
  done < "$HAND"
}

if [ -n "$HAND" ]; then
  hand > "$OUT/roh.tsv" || exit 2
else
  gen | awk -F'\t' -v ops="$OPS" -v b="$BEREICHE" '
    BEGIN { n = split(ops, o, " "); for (i = 1; i <= n; i++) an[o[i]] = 1; nb = split(b, bb, " ") }
    !($1 in an) { next }
    nb { ok = 0; for (i = 1; i <= nb; i++) { split(bb[i], r, ":"); if ($2 + 0 >= r[1] + 0 && $2 + 0 <= r[2] + 0) ok = 1 } if (!ok) next }
    { print }' > "$OUT/roh.tsv"
fi
awk -F'\t' '{ printf "%d\t%s\t%d\t%s\t%s\n", NR, $1, $2, $3, $4 }' "$OUT/roh.tsv" > "$OUT/mutanten.tsv"
N=$(wc -l < "$OUT/mutanten.tsv" | tr -d ' ')
echo "Mutanten: $N  (Datei: $LINTER)"
cut -f2 "$OUT/mutanten.tsv" | sort | uniq -c | sed 's/^/  /'
[ "$NURLISTE" = 1 ] && exit 0

# --------------------------------------------------------------- Arbeiter
bereite_vor() {   # Arbeitsverzeichnis $1 mit Kopie von src/
  local w="$OUT/w$1"
  mkdir -p "$w/src"
  cp -r "$ROOT/src/." "$w/src/"     # immer frisch: eine alte Kopie waere ein anderer Stand
}

# baut mit Linter-Datei $2 in Arbeitsverzeichnis $1 und liefert rc
baue() {
  local w="$OUT/w$1"
  cp "$2" "$w/$REL"
  rm -f "$w/lyxc.mut"
  ( cd "$w" && ulimit -v 8000000 && timeout 300 "$HOST" src/lyxc.lyx -o lyxc.mut >/dev/null 2>&1 )
}

# fahre die Tests mit dem Compiler $1; Ausgabe: "" = alle gruen, sonst der erste rote
fahre_tests() {
  local lyxc="$1" t rc
  for t in $TESTS; do
    ( cd "$ROOT" && ulimit -v 8000000 && LYXC="$lyxc" timeout "$TEST_TIMEOUT" bash "$t" >/dev/null 2>&1 ); rc=$?
    if [ "$rc" -ne 0 ]; then echo "$(basename "$t") rc=$rc"; return 0; fi
  done
  return 0
}

# Korpus: je Programm, Ziel und Schalter rc, Meldungen und Erzeugnis. Ein Korpus
# nur gueltiger Programme saehe eine entfernte sema-Pruefung nicht, darum gehoeren
# abzulehnende Programme dazu (tests/mutation_korpus).
korpus_zellen() {
  local p z f
  for p in $KORPUS; do
    if [ -d "$p" ]; then set -- "$p"/*.lyx; else set -- "$p"; fi
    for f in "$@"; do
      for z in x86_64 arm64 riscv; do
        printf '%s\t%s\t-\n%s\t%s\t-O2\n%s\t%s\t--runtime-checks\n' "$f" $z "$f" $z "$f" $z
      done
    done
  done
}

zelle() {   # zelle <compiler> <datei> <ziel> <schalter> <arbeitsdir> -> Kennzeile
  local t="" flags="" rc bin="$5/k.bin" sch="$4"
  [ "$sch" != - ] || sch=""       # "-": leeres Feld fiele bei IFS=Tab zusammen
  [ "$3" = x86_64 ] || t="--target=$3"
  [ -f "${2%.lyx}.flags" ] && flags="$(cat "${2%.lyx}.flags")"
  rm -f "$bin"
  ( cd "$5" && ulimit -c 0 && ulimit -v 8000000 && timeout 60 "$1" --std-path="$ROOT" $t $sch $flags "$2" -o k.bin ) >"$5/k.log" 2>&1
  rc=$?
  printf '%s %s %s\n' "$rc" "$(sha256sum < "$5/k.log" | cut -c1-16)" "$([ -f "$bin" ] && sha256sum < "$bin" | cut -c1-16)"
}

# rc 0 = bytegleich zur Grundlinie (ohne Wirkung), 1 = erste Abweichung gefunden
ohne_wirkung() {   # <compiler> <arbeitsdir>
  local f z fl soll
  while IFS=$'\t' read -r f z fl soll; do
    [ "$(zelle "$1" "$f" "$z" "$fl" "$2")" = "$soll" ] || return 1
  done < "$OUT/korpus.soll"
  return 0
}

# Selbstbau und Fixpunkt mit der mutierten Quelle; Ausgabe "" = unauffaellig
selbstbau() {   # <arbeitsdir>
  local w="$1" i g
  for g in "lyxc.mut gen2" "gen2 gen3"; do
    set -- $g
    for i in 1 2; do   # einmal wiederholen: Selbstbau scheitert ASLR-bedingt sporadisch
      ( cd "$w" && ulimit -c 0 && ulimit -v 8000000 && timeout 300 "./$1" --std-path="$ROOT" src/lyxc.lyx -o "$2" >/dev/null 2>&1 ) && break
      [ "$i" = 2 ] && { echo SELBSTBAU; return; }
    done
  done
  cmp -s "$w/gen2" "$w/gen3" || echo FIXPUNKT
  rm -f "$w/gen2" "$w/gen3"
}

arbeit() {   # arbeit <worker> <mutantenzeile...>
  local wk="$1" nr op ln desc rep
  while IFS=$'\t' read -r nr op ln desc rep; do
    local w="$OUT/w$wk" m="$OUT/w$wk/mutant.lyx"
    # Mutante erzeugen: Zeile ln ersetzen (rep leer = Zeile loeschen)
    REP="$rep" awk -v L="$ln" 'BEGIN { r = ENVIRON["REP"]; gsub(/@@NL@@/, "\n", r) }
      NR == L { print r; next } { print }' "$LINTER" > "$m"
    if ! baue "$wk" "$m"; then
      printf '%s\t%s\t%s\t%s\tUNGUELTIG\t-\n' "$nr" "$op" "$ln" "$desc"
      continue
    fi
    local erg urteil; erg="$(fahre_tests "$w/lyxc.mut")"
    if [ -n "$erg" ]; then urteil=GETOETET
    elif [ -n "$KORPUS" ] && ohne_wirkung "$w/lyxc.mut" "$w"; then urteil=OHNE_WIRKUNG; erg=-
    else
      urteil=""; [ "$SELBST" = 1 ] && urteil="$(selbstbau "$w")"
      urteil="${urteil:-UEBERLEBT}"; erg=-
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$nr" "$op" "$ln" "$desc" "$urteil" "$erg"
  done
}

# Grundlinie: der unveraenderte Linter muss alle Tests bestehen, sonst ist jedes Urteil wertlos
bereite_vor 0
baue 0 "$LINTER" || { echo "Grundlinie baut nicht" >&2; exit 1; }
g="$(fahre_tests "$OUT/w0/lyxc.mut")"
if [ -n "$g" ]; then echo "Grundlinie ROT: $g -- Abbruch (kein Urteil moeglich)" >&2; exit 1; fi
echo "Grundlinie gruen ($(echo $TESTS | wc -w) Tests)"

# Korpus-Grundlinie, zweimal: nichtdeterministische Zellen fliegen raus
if [ -n "$KORPUS" ]; then
  korpus_zellen > "$OUT/korpus.zellen"
  : > "$OUT/korpus.soll"; weg=0
  while IFS=$'\t' read -r f z fl; do
    a="$(zelle "$OUT/w0/lyxc.mut" "$f" "$z" "$fl" "$OUT/w0")"
    b="$(zelle "$OUT/w0/lyxc.mut" "$f" "$z" "$fl" "$OUT/w0")"
    if [ "$a" = "$b" ]; then printf '%s\t%s\t%s\t%s\n' "$f" "$z" "$fl" "$a" >> "$OUT/korpus.soll"; else weg=$((weg+1)); fi
  done < "$OUT/korpus.zellen"
  echo "Korpus: $(wc -l < "$OUT/korpus.soll") Zellen, $weg nichtdeterministisch verworfen"
fi

awk -F'\t' -v s="$START" -v n="$MAXN" '$1 >= s && $1 < s + n' "$OUT/mutanten.tsv" > "$OUT/auswahl.tsv"
if [ -n "$REST" ]; then   # alles nicht Getoetete des frueheren Laufs
  awk -F'\t' 'NR == FNR { if ($5 != "GETOETET" && $5 != "UNGUELTIG") u[$1] = 1; next } ($1 in u)' "$REST" "$OUT/auswahl.tsv" > "$OUT/auswahl.r" \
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
  { op[$2] = 1; n[$2 " " $5]++; g[$5]++ }
  END {
    split("GETOETET UEBERLEBT UNGUELTIG OHNE_WIRKUNG SELBSTBAU FIXPUNKT", k, " ")
    printf "%-5s %8s %9s %9s %12s %9s %8s\n", "Op", "getoetet", "ueberlebt", "ungueltig", "ohne_wirkung", "selbstbau", "fixpunkt"
    for (o in op) printf "%-5s %8d %9d %9d %12d %9d %8d\n", o, n[o " " k[1]], n[o " " k[2]], n[o " " k[3]], n[o " " k[4]], n[o " " k[5]], n[o " " k[6]]
    T = g["GETOETET"] + 0; nenner = T + g["UEBERLEBT"] + g["SELBSTBAU"] + g["FIXPUNKT"]
    printf "\nGESAMT: %d von %d getoetet (%.1f %%), %d ungueltig, %d ohne Wirkung (beide nicht im Nenner)\n", T, nenner, (nenner ? 100 * T / nenner : 0), g["UNGUELTIG"], g["OHNE_WIRKUNG"]
    printf "nur durch Selbstbau bemerkt: %d, nur durch Fixpunkt: %d (zaehlen nicht als getoetet)\n", g["SELBSTBAU"], g["FIXPUNKT"]
  }' "$OUT/ergebnis.tsv"
echo
echo "== toetende Tests"
awk -F'\t' '$5 == "GETOETET" { split($6, a, " "); c[a[1]]++ } END { for (t in c) printf "%6d  %s\n", c[t], t }' "$OUT/ergebnis.tsv" | sort -rn
