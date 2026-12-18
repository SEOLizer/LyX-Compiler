#!/usr/bin/env bash
# tools/fuzz_parser.sh — #3496: Fuzzing fuer Lexer und Parser. Ungueltige und
# ungewoehnliche Eingaben muessen kontrolliert enden: kein Signal, kein Haenger.
#
#   fuzz_parser.sh [-s start] [-n anzahl] [-t frist] [-v memKB] [-o dir] [-l]
#   -s/-n  Startwerte start..start+anzahl-1 (Vorgabe 1, 300). Fall N ist mit
#          "-s N -n 1" wiederholbar.
#   -t/-v  Deckel je Uebersetzung (Vorgabe 20 s, 4000000 kB)
#   -o     Ablage der roten Faelle (Vorgabe <repo>/build/fuzz-parser)
#   -l     langer Lauf: dazu die teuren festen Sonden
#
# Zwei Arten: feste Sonden, die sicher ungueltig sind (rc != 0 UND Meldung), und
# Mutationen aus dem Startwert (rot nur bei rc >= 124: Frist oder Signal; eine
# Mutation darf gueltig sein). Jeder dritte Fall ist strukturiert: Programm des
# Zufallserzeugers (#3465), daran Typ/Operator/Aufruf/Kontrollfluss veraendert.
# Umgebung: LYXC (Vorgabe <repo>/lyxc).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
START=1; ANZAHL=300; FRIST=20; MEM=4000000; OUT="$ROOT/build/fuzz-parser"; LANG_LAUF=0
while getopts "s:n:t:v:o:l" o; do
  case "$o" in s) START="$OPTARG";; n) ANZAHL="$OPTARG";; t) FRIST="$OPTARG";; v) MEM="$OPTARG";;
               o) OUT="$OPTARG";; l) LANG_LAUF=1;; *) exit 2;; esac
done
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
ROT=0; BEKANNT=0; FAELLE=0

# Eigener Generator statt $RANDOM: derselbe Startwert, dieselben Bytes.
rnd() { Z=$(( (Z * 1103515245 + 12345) & 0x7fffffff )); R=$(( (Z >> 8) % $1 )); }
# rep N TEXT — N-mal TEXT (ohne / und &).
rep() { head -c "$1" /dev/zero | tr '\0' x | sed "s/x/$2/g"; }

# lauf — uebersetzt $T/p.lyx; setzt RC und $T/log.
lauf() {
  (cd "$T" && ulimit -v "$MEM" && exec prlimit --core=1 timeout -s KILL "$FRIST" "$LYXC" --std-path="$ROOT" p.lyx -o aus) </dev/null >"$T/log" 2>&1
  RC=$?
  FAELLE=$((FAELLE+1))
}
rot() {
  ROT=$((ROT+1)); mkdir -p "$OUT"; cp "$T/p.lyx" "$OUT/$1.lyx"
  echo "FAIL $1: $2 (rc $RC) — $OUT/$1.lyx; kuerzen: tools/verkleinern.sh -m meldung -t $FRIST"
}

# ── Feste Sonden ──────────────────────────────────────────────────────────
# sonde NAME [ISSUE SYMPTOM] — $T/p.lyx ist ungueltig: rc != 0 und eine Meldung.
# ISSUE/SYMPTOM markieren einen offenen Befund: "bekannt" gilt nur fuer genau
# dieses Symptom (angenommen|Frist|Signal). Ist die Sonde wieder gruen, wird sie
# rot, damit die Markierung verschwindet (wie tests/known-red.txt).
sonde() {
  lauf
  local grund=""
  case $RC in
    124|137) grund=Frist ;;
    0) grund=angenommen ;;
    *) if [ $RC -ge 128 ]; then grund=Signal
       elif ! grep -qiE 'error|kann|cannot' "$T/log"; then grund="keine Meldung"; fi ;;
  esac
  if [ -z "$grund" ]; then
    [ -z "${2:-}" ] || rot "$1" "Markierung $2 veraltet, in tools/fuzz_parser.sh streichen"
  elif [ "$grund" = "${3:-}" ]; then echo "bekannt $1: $grund (rc $RC) $2"; BEKANNT=$((BEKANNT+1))
  else rot "$1" "$grund"; fi
}
u() { printf 'unit main;\n'; }
feste_sonden() {
  : > "$T/p.lyx"; sonde leer
  { u; echo 'fn main(): int64 { return 0;'; } > "$T/p.lyx"; sonde klammer-zu-fehlt
  { u; echo 'fn main(): int64 { return (1 + 2; }'; } > "$T/p.lyx"; sonde rund-zu-fehlt
  { u; echo 'fn main(: int64 { return 0; }'; } > "$T/p.lyx"; sonde kopf-kaputt
  { u; printf 'fn main(): int64 { return 0'; } > "$T/p.lyx"; sonde abgeschnitten
  { u; printf 'fn main(): int64 { var s: pchar := "ab'; } > "$T/p.lyx"; sonde zeichenkette-am-ende
  { u; printf 'fn main(): int64 { var s: pchar := "ab;\n return 0; }\n'; } > "$T/p.lyx"; sonde zeichenkette-offen "#3492" angenommen
  { u; printf "fn main(): int64 { var c: int64 := 'a;\\n return 0; }\\n"; } > "$T/p.lyx"; sonde zeichen-offen "#3492" angenommen
  { u; printf 'fn main(): int64 { return 0; }\n/* offen\nfn x( {{{\n'; } > "$T/p.lyx"; sonde kommentar-offen "#3492" angenommen
  { u; printf 'fn main(): int64 { return 0; }\n\0fn kaputt( {{{\n'; } > "$T/p.lyx"; sonde nullbyte "#3492" angenommen
  { u; printf 'fn main(): int64 { return '; rep 100000 '('; printf 1; rep 100000 ')'; echo '; }'; } > "$T/p.lyx"; sonde rund-100000
  { u; printf 'fn main(): int64 { return '; rep 100000 '['; echo '1; }'; } > "$T/p.lyx"; sonde eckig-100000
  { u; printf 'fn main(): int64 { '; rep 100000 '{'; echo ' return 0; }'; } > "$T/p.lyx"; sonde block-offen-100000
  { u; printf 'var a: '; rep 100000 'array<'; echo 'int64; fn main(): int64 { return 0; }'; } > "$T/p.lyx"; sonde typ-100000
  { u; printf 'fn main(): int64 { return '; rep 100000 A; echo '; }'; } > "$T/p.lyx"; sonde name-100000
  { u; printf 'fn main(): int64 { return \xc3\xa4\xf0\x9f\x92\xa5; }\n'; } > "$T/p.lyx"; sonde unicode
}
# Teuer: unaere Kette ist quadratisch, tiefe Bloecke sprengen den Speicher.
lange_sonden() {
  # shortcut: #TODO-Platzhalter, bis die Issues angelegt sind.
  { u; printf 'fn main(): int64 { return '; rep 100000 '- '; echo '1; }'; } > "$T/p.lyx"; sonde unaer-100000 "#TODO-unaer-quadratisch" Frist
  { u; printf 'fn main(): int64 { '; rep 2000000 '{'; rep 2000000 '}'; echo ' return x; }'; } > "$T/p.lyx"; sonde block-2000000 "#TODO-speicher-signal" Signal
}

# ── Mutationen ────────────────────────────────────────────────────────────
LC_ALL=C; export LC_ALL
SAAT=("$ROOT"/tests/differenz/*.lyx)
# text_mutation DATEI -> $T/p.lyx; Stelle und Art aus dem Startwert.
text_mutation() {
  local f="$1" n p q k
  n=$(wc -c < "$f"); rnd $((n+1)); p=$R; rnd 40; q=$((R+1))
  rnd 12; k=$R
  {
    head -c $p "$f"
    case $k in
      0) ;;                                             # abgeschnitten
      1) rnd 8; local c='(){}[]<>'; printf '%s' "${c:R:1}" ;;
      2) printf '"' ;;
      3) printf "'" ;;
      4) printf '/*' ;;
      5) printf '\0' ;;
      6) printf '\xc3\xa4\xe2\x80\x8b\xf0\x9f\x92\xa5\xff' ;;
      7) rep $((q * 2500)) a ;;
      8) rnd 6; local o=('(' '{' '[' 'if (1==1) { ' '!' 'a<'); rep $((q * 100)) "${o[R]}" ;;
      9|10|11) ;;
    esac
    case $k in
      0) ;;
      9) tail -c +$((p+1+q)) "$f" ;;                    # Bereich geloescht
      10) head -c $((p+q)) "$f" | tail -c $q; tail -c +$((p+1)) "$f" ;;  # verdoppelt
      11) local j; for ((j = 0; j < q; j++)); do rnd 256; printf "\\$(printf %o $R)"; done   # Binaerbytes
          tail -c +$((p+1)) "$f" ;;
      *) tail -c +$((p+1)) "$f" ;;
    esac
  } > "$T/p.lyx"
}
# baum_mutation — strukturiert: an einem erzeugten Programm (#3465).
baum_mutation() {
  bash "$ROOT/tests/differenz_zufall_test.sh" --erzeuge "$1" > "$T/s.lyx" || { echo "FAIL Erzeuger $1"; exit 1; }
  local n z a b
  n=$(wc -l < "$T/s.lyx"); rnd $((n-2)); z=$((R+3))
  rnd 8
  case $R in
    0) local t=(pchar bool f64 S0 Nichtda '[8]int32' 'array<int64>' void); rnd 8; a=$R
       sed -E "${z}s/u?int(8|16|32|64)/${t[a]//\[/\\[}/" "$T/s.lyx" ;;
    1) local o=(':=' '==' '\&\&' '.' 'as' '=' '->' '::'); rnd 8; sed -E "${z}s/ ([+*/%^|-]|<<|>>) / ${o[R]} /" "$T/s.lyx" ;;
    2) sed -E '/g0\(/{s/g0\(([^,]*), /g0(/}' "$T/s.lyx" ;;
    3) sed -E "s/:= g0\(/:= g0(0, /; ${z}s/PrintInt\(([^)]*)\)/PrintInt(\1, \1)/" "$T/s.lyx" ;;
    4) local s=('break;' 'continue;' 'else { }' 'return;' 'case 1:' 'fn q() {' '}' 'unit x;'); rnd 8; sed "${z}i\\
${s[R]}" "$T/s.lyx" ;;
    5) sed "${z}p" "$T/s.lyx" ;;
    6) sed "${z}d" "$T/s.lyx" ;;
    7) sed -E "${z}s/while \(/if (/; ${z}s/(v[0-9]|a[0-9]+)/\1.\1()/; ${z}s/if \(/match (/" "$T/s.lyx" ;;
  esac > "$T/p.lyx"
}

feste_sonden
[ $LANG_LAUF = 1 ] && lange_sonden
for ((i = START; i < START + ANZAHL; i++)); do
  Z=$(( (i * 2654435761) & 0x7fffffff )); rnd 1
  if [ $((i % 3)) = 0 ]; then baum_mutation $i
  else rnd ${#SAAT[@]}; text_mutation "${SAAT[R]}"; fi
  lauf
  [ $RC -ge 124 ] && rot "fall-$i" "Frist oder Signal"
done

echo "--- $FAELLE Faelle (Startwerte $START..$((START+ANZAHL-1))), $ROT rot, $BEKANNT bekannt"
[ $ROT = 0 ]
