#!/usr/bin/env bash
# tools/emi.sh — #3498: metamorphe Tests (Equivalence Modulo Inputs).
#
# Je Grundprogramm und Umformung entsteht eine gleichwertige Variante; sie
# laeuft im Differenzlaeufer (x86-64/arm64/riscv, -O0/-O2) gegen die Ausgabe des
# Grundprogramms. Je Umformung wird gezaehlt, wie oft sie anwendbar war und wie
# oft sie das x86-Erzeugnis geaendert hat: eine Umformung, die nie Code
# aendert, prueft nichts und macht den Lauf rot.
#
#   tools/emi.sh [-z N] [-o dir] [Datei.lyx | Verzeichnis]...
#     -z N   zusaetzlich N Zufallsprogramme (#3465, Startwerte 1..N)
#     -o     Arbeitsverzeichnis behalten (abweichende Varianten liegen dort)
#   ohne Argumente: tests/differenz
#   EMI_UMF="..."   Auswahl der Umformungen      EMI_JOBS  parallele Laeufer (2)
#   EMI_MUTATION=1  eingebauter Fehler (totzweig laeuft doch) — MUSS rot werden
#
# Die Umformungen sind Textumformungen auf einer Zeile je Anweisung. Zeilenzahl
# bleibt gleich (Hilfsfunktionen haengen am Ende): ein Codeunterschied stammt
# von der Umformung, nicht von verschobenen Zeilennummern.
# shortcut: kein AST — Anweisungsformen, die die Muster nicht treffen, bleiben
# unveraendert; for-Schleifen werden nicht umgeformt.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
[ -x "$LYXC" ] || { echo "kein Compiler: $LYXC" >&2; exit 2; }
UMF="${EMI_UMF:-zwischen teilen iftrue auslagern totzweig umbenennen schleife}"

# normal DATEI — eine Anweisung je Zeile (Zeichenketten und Kommentare bleiben).
normal() {
  awk '{
    n = length($0); out = ""; q = ""
    for (i = 1; i <= n; i++) {
      c = substr($0, i, 1); d = substr($0, i, 2)
      if (q != "") { out = out c; if (c == "\\") { out = out substr($0, ++i, 1) } else if (c == q) q = ""; continue }
      if (block) { if (d == "*/") { block = 0; i++ } continue }
      if (d == "//") break
      if (d == "/*") { block = 1; i++; continue }
      if (c == "\"" || c == "\047") q = c
      if (c == "(") tief++; if (c == ")") tief--
      out = out c
      if (tief == 0 && (c == ";" || c == "{" || c == "}")) { aus(out); out = "" }
    }
    aus(out)
  }
  function aus(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); if (s != "") print s }' "$1"
}

# forme UMFORMUNG — stdin: normalisierte Quelle, stdout: Variante.
forme() {
  awk -v umf="$1" -v mut="${EMI_MUTATION:-0}" '
  # maske: Zeichenketten durch "_" ersetzt, gleiche Laenge.
  function maske(s,   i, c, q, o) {
    q = ""; o = ""
    for (i = 1; i <= length(s); i++) {
      c = substr(s, i, 1)
      if (q != "") { if (c == "\\") { o = o "__"; i++; continue } if (c == q) { q = ""; o = o c } else o = o "_"; continue }
      if (c == "\"" || c == "\047") q = c
      o = o c
    }
    return o
  }
  # zerlege E an der letzten Stelle der schwaechsten Stufe (+ -, sonst *) -> L, OP, R
  function zerlege(e,   i, c, t, plus, mal, p, auf, k) {
    if (substr(e, 1, 1) == "(" && substr(e, length(e)) == ")") {
      t = 0; auf = 1
      for (i = 1; i < length(e); i++) { c = substr(e, i, 1); if (c == "(") t++; if (c == ")") t--; if (t == 0) auf = 0 }
      if (auf) e = substr(e, 2, length(e) - 2)
    }
    t = 0; plus = 0; mal = 0
    for (i = 1; i <= length(e); i++) {
      c = substr(e, i, 1)
      if (c == "(" || c == "[") t++; else if (c == ")" || c == "]") t--
      else if (t == 0) {
        if (index("<>=&|^!?,\"\047", c) || substr(e, i, 4) == " as ") return 0
        k = substr(e, i - 1, 3)
        if (k == " + " || k == " - ") plus = i
        if (k == " * ") mal = i
        if (k == " / " || k == " % ") mal = 0
      }
    }
    p = plus ? plus : mal
    if (!p) return 0
    L = substr(e, 1, p - 2); OP = substr(e, p, 1); R = substr(e, p + 2)
    return 1
  }
  # worte E: alle Bezeichner bekannt int64? -> Liste in LISTE (hoechstens 6)
  function nur_int64(e,   r, w, gesehen, n) {
    if (e !~ /^[A-Za-z0-9_ ()+*&|^-]+$/ || e ~ /[A-Za-z_][A-Za-z0-9_]* *\(/) return 0
    r = e; LISTE = ""; PARAM = ""; n = 0
    while (match(r, /[A-Za-z0-9_]+/)) {
      w = substr(r, RSTART, RLENGTH); r = substr(r, RSTART + RLENGTH)
      if (w ~ /^[0-9]/) continue
      if (!(w in I64) || (w in ANDERS)) return 0
      if (!(w in gesehen)) { gesehen[w] = 1; n++; LISTE = LISTE (LISTE == "" ? "" : ", ") w; PARAM = PARAM (PARAM == "" ? "" : ", ") w ": int64" }
    }
    return n <= 6
  }
  function hilf(s) { HILF[++nh] = s }
  { Z[NR] = $0 }
  # Typen und Namen sammeln
  {
    m = maske($0); r = m
    while (match(r, /[A-Za-z_][A-Za-z0-9_]* *: *[A-Za-z_\[][A-Za-z0-9_\[\]<>?]*/)) {
      w = substr(r, RSTART, RLENGTH); r = substr(r, RSTART + RLENGTH)
      split(w, a, / *: */); if (a[2] == "int64") I64[a[1]] = 1; else ANDERS[a[1]] = 1
    }
    if (m ~ /^var [a-z]/) { split(substr(m, 5), a, /[^A-Za-z0-9_]/); VARN[a[1]] = 1 }
    if (m ~ /(^|[ (,])[a-z][A-Za-z0-9_]* *:[^=]/ && m ~ /^(pub )?fn /) {
      r = m; sub(/^[^(]*\(/, "", r)
      while (match(r, /[A-Za-z_][A-Za-z0-9_]* *:/)) { w = substr(r, RSTART, RLENGTH - 1); gsub(/ /, "", w); VARN[w] = 1; r = substr(r, RSTART + RLENGTH) }
    }
    if (m ~ /^fn [A-Za-z_]/ && tiefe_s == 0) { w = substr(m, 4); sub(/[^A-Za-z0-9_].*/, "", w); if (w != "main") VARN[w] = 1 }
    r = m
    while (match(r, /\.[A-Za-z_][A-Za-z0-9_]*/)) { FELD[substr(r, RSTART + 1, RLENGTH - 1)] = 1; r = substr(r, RSTART + RLENGTH) }
    # Felder und Methoden: alles, was im Rumpf eines Typs deklariert wird.
    if (tiefe_s > 0 && art[tiefe_s] == "typ") {
      r = m
      if (match(r, /(fn )?[A-Za-z_][A-Za-z0-9_]* *[:(<]/)) { w = substr(r, RSTART, RLENGTH - 1); sub(/^fn /, "", w); gsub(/ /, "", w); FELD[w] = 1 }
    }
    if (m ~ /\{$/) { tiefe_s++; art[tiefe_s] = (m ~ /(^| )fn /) ? "fn" : (m ~ /(^| )type /) ? "typ" : art[tiefe_s - 1] }
    if (m ~ /^\}/ && tiefe_s > 0) tiefe_s--
  }
  END {
    tiefe = 0; split("", art)
    for (i = 1; i <= NR; i++) {
      s = Z[i]; m = maske(s)
      in_fn = (tiefe > 0 && art[tiefe] == "fn")
      # einfache Anweisung: Zuweisung oder Aufruf
      einfach = in_fn && m ~ /;$/ && m !~ /[{}]/ && m ~ /(:=|\()/ &&
        m !~ /^(var|con|return|defer|break|continue|type|fn|pub|virtual|override|case|import|unit|if|while|for|else|match|throw|panic|exit)[^A-Za-z0-9_]/
      if (umf == "zwischen" && in_fn && m ~ /^var [A-Za-z0-9_]+: *(u?int(8|16|32|64)|[ui](8|16|32|64)|bool|f64|pchar) *:= *[^\[{]*;$/) {
        kopf = substr(s, 1, index(s, ":=") - 1); e = substr(s, index(s, ":=") + 2); sub(/;$/, "", e)
        name = kopf; sub(/^var /, "", name); sub(/:.*/, "", name); typ = kopf; sub(/^[^:]*:/, "", typ)
        k++; s = "var emiZ" k ":" typ ":=" e "; var " name ":" typ ":= emiZ" k ";"
      } else if (umf == "teilen" && in_fn && m ~ /^var [A-Za-z0-9_]+: *int64 *:= .*;$/) {
        e = substr(s, index(s, ":=") + 3); sub(/;$/, "", e)
        if (zerlege(e)) { k++; s = "var emiT" k ": int64 := " L "; " substr(s, 1, index(s, ":=") + 2) "emiT" k " " OP " " R ";" }
      } else if (umf == "iftrue" && einfach) {
        s = "if (true) { " s " }"
      } else if (umf == "auslagern" && in_fn) {
        if (m ~ /^Print(Str|Ln)?\("_*"c?\);$/) { k++; hilf("fn emiS" k "() { " s " }"); s = "emiS" k "();" }
        else if (m ~ /^PrintInt\([A-Za-z_][A-Za-z0-9_]*\);$/) {
          w = substr(s, 10, length(s) - 11)
          if ((w in I64) && !(w in ANDERS)) { k++; hilf("fn emiP" k "(v: int64) { PrintInt(v); }"); s = "emiP" k "(" w ");" }
        } else if (m ~ /^(var [A-Za-z0-9_]+: *int64|[A-Za-z_][A-Za-z0-9_]*) *:= .*;$/) {
          p = index(s, ":=") + 3; e = substr(s, p); sub(/;$/, "", e)
          ziel = s; sub(/^var /, "", ziel); sub(/[: ].*/, "", ziel)
          if ((ziel in I64) && !(ziel in ANDERS) && e ~ /[-+*&|^]/ && nur_int64(e)) {
            k++; hilf("fn emiH" k "(" PARAM "): int64 { return " e "; }"); s = substr(s, 1, p - 1) "emiH" k "(" LISTE ");"
          }
        }
      } else if (umf == "totzweig" && in_fn) {
        vgl = (mut == 1) ? "==" : "!="
        if (m ~ /^var [A-Za-z0-9_]+: *int64 *:= .*;$/) {
          name = substr(s, 5); sub(/:.*/, "", name); k++
          s = s " if (emiNull " vgl " 0) { " name " := " name " * 7 + 1; PrintInt(" name "); }"
        } else if (einfach) { k++; s = "if (emiNull " vgl " 0) { PrintStr(\"tot\"); } " s }
      } else if (umf == "schleife" && in_fn && m ~ /^while *\(.*\) *(do *)?\{$/) {
        c = s; sub(/^while */, "", c); sub(/ *\{$/, "", c); sub(/ *do$/, "", c)
        k++; s = "while (true) { if (!" c ") { break; }"
      }
      if (umf == "umbenennen") {
        o = ""; r = s; rm = m; vor = ""
        while (match(rm, /[A-Za-z_][A-Za-z0-9_]*/)) {
          w = substr(rm, RSTART, RLENGTH); vor = substr(rm, RSTART - 1, RSTART > 1 ? 1 : 0)
          o = o substr(r, 1, RSTART - 1)
          if ((w in VARN) && !(w in FELD) && vor != "." && vor != "\"" && vor !~ /[0-9]/) { o = o w "_umbenannt"; k++ } else o = o substr(r, RSTART, RLENGTH)
          r = substr(r, RSTART + RLENGTH); rm = substr(rm, RSTART + RLENGTH)
        }
        s = o r
      }
      print s
      if (m ~ /\{$/) { tiefe++; art[tiefe] = (m ~ /(^| )fn /) ? "fn" : (m ~ /(^| )type /) ? "typ" : art[tiefe - 1] }
      if (m ~ /^\}/ && tiefe > 0) tiefe--
    }
    for (i = 1; i <= nh; i++) print HILF[i]
    if (umf == "totzweig" && k) print "var emiNull: int64 := 0;"
  }'
}

# bauhash QUELLE SCHALTER -> Pruefsumme des x86-Erzeugnisses: -O0, -O2 und die
# Objektdatei (nur sie traegt Funktionsnamen — sonst aendert "umbenennen"
# nichts Messbares). Gleicher Dateiname fuer Grundprogramm und Variante.
bauhash() {
  local d o; d="$(mktemp -d)"; cp "$1" "$d/p.lyx"
  for o in -O0 -O2 --emit=obj; do
    rm -f "$d/p.bin"
    (cd "$ROOT" && "$LYXC" --std-path="$ROOT" $o $2 "$d/p.lyx" -o "$d/p.bin") >/dev/null 2>&1 &&
      sha256sum < "$d/p.bin"
  done
  rm -rf "$d"
}

# ein_programm WORK GRUND.lyx — schreibt je Umformung "umf Urteil" nach stdout.
ein_programm() {
  local w="$1" src="$2" base="${2%.lyx}" name d u flags="" hg hv
  name="$(basename "$(dirname "$base")")_${base##*/}"
  d="$w/$name"; mkdir -p "$d"
  normal "$src" > "$d/grund.lyx"
  [ -f "$base.flags" ] && { cp "$base.flags" "$d/grund.flags"; flags="$(cat "$base.flags")"; }
  [ -f "$base.rc" ] && cp "$base.rc" "$d/grund.rc"
  if [ -f "$base.expected" ]; then cp "$base.expected" "$d/grund.expected"
  else # Zufallsprogramm: Soll ist x86 -O0.
    (cd "$ROOT" && "$LYXC" --std-path="$ROOT" -O0 "$d/grund.lyx" -o "$d/soll.bin") >/dev/null 2>&1 || { echo "- uebersprungen $name (uebersetzt nicht)"; return; }
    (ulimit -c 0; ulimit -v 4000000; timeout 20 "$d/soll.bin" > "$d/grund.expected" 2>/dev/null; echo $? > "$d/grund.rc")
  fi
  bash "$ROOT/tests/differenz_test.sh" "$d/grund.lyx" > "$d/grund.log" 2>&1 ||
    { echo "- uebersprungen $name (Grundprogramm weicht schon ab)"; return; }
  hg="$(bauhash "$d/grund.lyx" "$flags")"
  for u in $UMF; do
    forme "$u" < "$d/grund.lyx" > "$d/$u.lyx"
    cmp -s "$d/grund.lyx" "$d/$u.lyx" && continue
    for e in expected rc flags; do [ -f "$d/grund.$e" ] && cp "$d/grund.$e" "$d/$u.$e"; done
    hv="$(bauhash "$d/$u.lyx" "$flags")"
    [ "$hg" != "$hv" ] && echo "$u geaendert $name" || echo "$u gleich $name"
    bash "$ROOT/tests/differenz_test.sh" "$d/$u.lyx" > "$d/$u.log" 2>&1 || echo "$u abweichend $name $d/$u.log"
  done
}

if [ "${1:-}" = --eins ]; then ein_programm "$2" "$3"; exit 0; fi
if [ "${1:-}" = --forme ]; then normal "$3" | forme "$2"; exit; fi

ZUFALL=0; WORK=""
while getopts "z:o:" o; do
  case "$o" in z) ZUFALL="$OPTARG" ;; o) WORK="$OPTARG" ;; *) exit 2 ;; esac
done
shift $((OPTIND-1))
[ $# -gt 0 ] || set -- "$ROOT/tests/differenz"
if [ -z "$WORK" ]; then WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT; fi
mkdir -p "$WORK/zufall"; WORK="$(realpath "$WORK")"

: > "$WORK/liste"
for a in "$@"; do
  if [ -d "$a" ]; then ls "$(realpath "$a")"/*.lyx >> "$WORK/liste"; else realpath -e "$a" >> "$WORK/liste" || exit 2; fi
done
for ((n=1; n<=ZUFALL; n++)); do
  bash "$ROOT/tests/differenz_zufall_test.sh" --erzeuge $n > "$WORK/zufall/$n.lyx"; echo "$WORK/zufall/$n.lyx" >> "$WORK/liste"
done

export LYXC EMI_UMF="$UMF"
xargs -P"${EMI_JOBS:-2}" -I{} bash "$0" --eins "$WORK" {} < "$WORK/liste" > "$WORK/erg"

rot=0
grep '^- uebersprungen' "$WORK/erg" | sort | cut -c3-
printf '%-11s %9s %9s %10s\n' Umformung angewandt "Code neu" abweichend
for u in $UMF; do
  g=$(grep -c "^$u geaendert " "$WORK/erg"); gl=$(grep -c "^$u gleich " "$WORK/erg"); ab=$(grep -c "^$u abweichend " "$WORK/erg")
  printf '%-11s %9s %9s %10s\n' "$u" $((g+gl)) "$g" "$ab"
  [ "$g" -gt 0 ] || { echo "FAIL $u: aendert nirgends den Code — prueft nichts"; rot=1; }
done
while read -r u _ name log; do
  rot=1; echo "FAIL $u $name"; grep -v '^---' "$log" | head -12
done < <(grep ' abweichend ' "$WORK/erg" | sort)
echo "--- $(wc -l < "$WORK/liste") Grundprogramme, $([ $rot = 0 ] && echo gruen || echo ROT)"
exit $rot
