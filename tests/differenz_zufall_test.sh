#!/usr/bin/env bash
# tests/differenz_zufall_test.sh — Zufallsprogramme mit definiertem Verhalten
# (ebnf.md §20.3) ueber x86-64/arm64/riscv, je -O0/-O2 (#3465). Der Vergleich
# ist der von tests/differenz_bestand_test.sh (--eins).
#
#   differenz_zufall_test.sh                  kurzer Lauf, feste Startwerte 1..40
#   ZUFALL_LANG=1 differenz_zufall_test.sh    langer Lauf, Startwerte 1..2000
#   ZUFALL_VON=N ZUFALL_ANZAHL=M              anderer Bereich
#   differenz_zufall_test.sh --erzeuge N      Programm zum Startwert N ausgeben
#   differenz_zufall_test.sh --verkleinere F  abweichendes Programm F kuerzen
#
# Abweichende Programme liegen samt Kurzfassung unter build/differenz-zufall/.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
export LYXC

# ── Erzeuger ──────────────────────────────────────────────────────────────
# Eigener Generator statt $RANDOM: derselbe Startwert liefert auf jeder
# Maschine und jeder bash dieselben Bytes. rnd N -> $R in [0,N); ohne Subshell,
# sonst ginge der Zustand verloren.
rnd() { Z=$(( (Z * 1103515245 + 12345) & 0x7fffffff )); R=$(( (Z >> 16) % $1 )); }
TYPEN=(int8 int16 int32 int64 uint8 uint16 uint32 uint64)
KONST=(0 1 2 3 7 8 63 64 127 128 255 256 32767 32768 65535 65536 2147483647 2147483648 4294967295 4294967296 9223372036854775807)

# ausdruck TIEFE -> $E. Namen aus NAMEN. Jeder Divisor liegt in 1..8 (weder 0
# noch -1), jede Schiebeweite in 0..63, jeder Index in 0..7.
ausdruck() {
  local t=$1 a b op
  rnd 10
  if [ $t -le 0 ] || [ $R -lt 2 ]; then
    rnd 4
    case $R in
      0) rnd ${#KONST[@]}; E=${KONST[R]} ;;
      1) rnd ${#KONST[@]}; E="(0 - ${KONST[R]})" ;;
      *) rnd ${#NAMEN[@]}; E=${NAMEN[R]} ;;
    esac
    return
  fi
  ausdruck $((t-1)); a=$E
  ausdruck $((t-1)); b=$E
  rnd 12
  case $R in
    0|1) E="($a + $b)" ;;
    2) E="($a - $b)" ;;
    3) E="($a * $b)" ;;
    4) rnd 3; op=${OPS_BIT[R]}; E="($a $op $b)" ;;
    5) E="($a / (($b & 7) + 1))" ;;
    6) E="($a % (($b & 7) + 1))" ;;
    7) E="($a << ($b & 63))" ;;
    8) E="($a >> ($b & 63))" ;;
    9) rnd 8; E="(($a) as ${TYPEN[R]})" ;;
    *) E="($a + $b)" ;;
  esac
}
OPS_BIT=('&' '|' '^')
OPS_VGL=('<' '<=' '>' '>=' '==' '!=')

# Eine Anweisung je Zeile: der Verkleinerer streicht zeilenweise.
erzeuge() {
  Z=$(( $1 & 0x7fffffff ))
  local i j n p q ty args summe NAMEN
  echo "// Startwert $1 (tests/differenz_zufall_test.sh)"
  echo "type S0 = struct { a: int8; b: uint16; c: int32; d: uint64; e: int16; };"
  # Funktion mit 9..12 Parametern: die Argumente sind frei von Seiteneffekten,
  # die Auswertungsreihenfolge ueber 6 Woertern (undefiniert) zaehlt so nicht.
  rnd 4; n=$((9 + R))
  NAMEN=(); p=""
  for ((i=0; i<n; i++)); do rnd 8; p+="${p:+, }p$i: ${TYPEN[R]}"; NAMEN+=(p$i); done
  summe="p0"; for ((i=1; i<n; i++)); do summe="($summe * 31 + p$i)"; done
  ausdruck 3
  echo "fn g0($p): int64 { return $summe + $E; }"
  echo "fn main(): int64 {"
  NAMEN=(1 2 3)
  for ((i=0; i<8; i++)); do
    rnd ${#KONST[@]}; q=${KONST[R]}
    echo "  var v$i: ${TYPEN[i]} := $q;"
    NAMEN+=(v$i)
  done
  echo "  var feld: [8]int32;"
  echo "  var s: S0;"
  for q in a b c d e; do ausdruck 1; echo "  s.$q := $E;"; NAMEN+=(s.$q); done
  for ((i=0; i<8; i++)); do ausdruck 1; echo "  feld[$i] := $E;"; NAMEN+=("feld[$i]"); done
  rnd 8; n=$((10 + R))
  for ((j=0; j<n; j++)); do
    rnd 8
    case $R in
      0) ausdruck 3; q=$E; rnd 8; echo "  v$R := $q;" ;;
      1) ausdruck 2; q=$E; ausdruck 2; echo "  feld[($q) & 7] := $E;" ;;
      2) ausdruck 2; q=$E; rnd 5; local f=(a b c d e); echo "  s.${f[R]} := $q;" ;;
      3) ausdruck 2; q=$E; ausdruck 2; p=$E; rnd 6; args=${OPS_VGL[R]}; rnd 8; i=$R; ausdruck 2
         echo "  if (($q) $args ($p)) { v$i := $E; } else { PrintInt($j); Print(\"\\n\"); }" ;;
      4) rnd 5; q=$((R+1)); rnd 8; i=$R; ausdruck 2
         echo "  var l$j: int64 := 0; while (l$j < $q) { v$i := v$i + $E + l$j; l$j := l$j + 1; }" ;;
      5) args=""; p=${#NAMEN[@]}
         for ((i=0; i<12; i++)); do ausdruck 1; args+="${args:+, }$E"; [ $i = $((ANZ_PARAM-1)) ] && break; done
         rnd 8; echo "  v$R := g0($args);" ;;
      6) ausdruck 3; echo "  var t$j: int64 := $E; PrintInt(t$j); Print(\"\\n\");" ;;
      7) ausdruck 2; q=$E; ausdruck 2; p=$E; rnd 6
         echo "  var b$j: int64 := 0; if (($q) ${OPS_VGL[R]} ($p)) { b$j := 1; } PrintInt(b$j); Print(\"\\n\");" ;;
    esac
  done
  local k=0
  for q in "${NAMEN[@]:3}"; do
    echo "  var a$k: int64 := $q; PrintInt(a$k); Print(\"\\n\");"; k=$((k+1))
  done
  echo "  return 0;"
  echo "}"
}
# Die Parameterzahl von g0 muss der Aufruf kennen: sie ist der erste Zug.
erzeuge_fest() {
  Z=$(( $1 & 0x7fffffff )); rnd 4; ANZ_PARAM=$((9 + R))
  erzeuge "$1"
}

# ── Verkleinerer ──────────────────────────────────────────────────────────
# signatur DATEI -> welche Zellen wie abweichen. Ein Kandidat, der nirgends
# mehr uebersetzt, hat eine andere Signatur und wird verworfen.
signatur() {
  bash "$ROOT/tests/differenz_bestand_test.sh" --eins "$1" |
    grep -oE 'uebersetzt auf keinem Ziel|(x86|arm64|riscv)-O[02]=(uebersetzt-nicht|rc[0-9]+(\+stdout)?(\+stderr)?)' | tr '\n' ' '
}
# interessant DATEI — VERKL_PRUEF ersetzt das Urteil (Selbsttest).
interessant() {
  if [ -n "${VERKL_PRUEF:-}" ]; then $VERKL_PRUEF "$1"; else [ "$(signatur "$1")" = "$SOLLSIG" ]; fi
}
verkleinere() {
  local ein="$1" aus="$2" dir n stueck i geaendert
  dir="$(mktemp -d)"; cp "$ein" "$aus"
  if [ -z "${VERKL_PRUEF:-}" ]; then
    SOLLSIG="$(signatur "$ein")"
    [ -n "$SOLLSIG" ] || { echo "verkleinere: $ein weicht nicht ab" >&2; return 1; }
  fi
  # 1) Zeilenbloecke streichen, Blockgroesse halbierend, bis nichts mehr geht.
  geaendert=1
  while [ $geaendert = 1 ]; do
    geaendert=0
    n=$(wc -l < "$aus")
    for ((stueck = n/2; stueck >= 1; stueck /= 2)); do
      i=1
      while [ $i -le "$(wc -l < "$aus")" ]; do
        sed "$i,$((i+stueck-1))d" "$aus" > "$dir/k.lyx"
        if interessant "$dir/k.lyx"; then cp "$dir/k.lyx" "$aus"; geaendert=1
        else i=$((i+stueck)); fi
      done
    done
    # 2) innerste Klammer "(A op B)" durch A oder B ersetzen.
    local zeile=1 teil seite neu alt
    while [ $zeile -le "$(wc -l < "$aus")" ]; do
      alt="$(sed -n "${zeile}p" "$aus")"
      while IFS= read -r teil; do
        [ -n "$teil" ] || continue
        for seite in 's/^(\([^ ]*\) .*/\1/' 's/.* \([^ ]*\))$/\1/'; do
          neu="$(sed "$seite" <<<"${teil}")"
          { head -n $((zeile-1)) "$aus"; printf '%s\n' "${alt/"$teil"/"$neu"}"; tail -n +$((zeile+1)) "$aus"; } > "$dir/k.lyx"
          if interessant "$dir/k.lyx"; then cp "$dir/k.lyx" "$aus"; geaendert=1; alt="$(sed -n "${zeile}p" "$aus")"; break; fi
        done
      done < <(grep -oE '\([A-Za-z0-9_.]+ ([-+*/%&|^]|<<|>>) [A-Za-z0-9_.]+\)' <<<"$alt")
      zeile=$((zeile+1))
    done
  done
  rm -rf "$dir"
}

case "${1:-}" in
  --erzeuge) erzeuge_fest "$2"; exit 0 ;;
  --verkleinere) verkleinere "$(realpath "$2")" "$(realpath "$2").klein.lyx" && cat "$2.klein.lyx"; exit ;;
  --ein-wert)  # ein Startwert, fuer xargs: "<N> <Urteil>"
    erzeuge_fest "$2" > "$3/z$2.lyx"
    echo "$2 $(bash "$ROOT/tests/differenz_bestand_test.sh" --eins "$3/z$2.lyx" | cut -f2)"; exit 0 ;;
esac

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# Selbstpruefungen: Erzeuger bytegleich, Verkleinerer kuerzt auf das Minimum.
bash "$0" --erzeuge 7 > "$TMP/a"; bash "$0" --erzeuge 7 > "$TMP/b"; bash "$0" --erzeuge 8 > "$TMP/c"
if cmp -s "$TMP/a" "$TMP/b" && ! cmp -s "$TMP/a" "$TMP/c"; then ok "gleicher Startwert bytegleich, anderer verschieden"; else no "Erzeuger nicht wiederholbar"; fi
printf 'eins\nx := (MARKE + 2);\ndrei\nvier\nfuenf\n' > "$TMP/v.lyx"
VERKL_PRUEF="grep -q MARKE" verkleinere "$TMP/v.lyx" "$TMP/v.klein"
[ "$(cat "$TMP/v.klein")" = 'x := MARKE;' ] && ok "Verkleinerer" || no "Verkleinerer: $(cat "$TMP/v.klein")"

VON="${ZUFALL_VON:-1}"
ANZAHL="${ZUFALL_ANZAHL:-$([ "${ZUFALL_LANG:-0}" = 1 ] && echo 2000 || echo 40)}"
seq "$VON" $((VON + ANZAHL - 1)) | xargs -P"${DIFF_JOBS:-4}" -I{} bash "$0" --ein-wert {} "$TMP" | sort -n > "$TMP/erg"
[ "$(wc -l < "$TMP/erg")" = "$ANZAHL" ] || no "nicht jeder Startwert hat ein Urteil"
ab=0
while read -r n urteil; do
  [ "$urteil" = gleich ] && continue
  ab=$((ab+1)); no "Startwert $n $urteil"
  [ $ab -le 3 ] || continue   # Verkleinern kostet Minuten
  mkdir -p "$ROOT/build/differenz-zufall"
  cp "$TMP/z$n.lyx" "$ROOT/build/differenz-zufall/$n.lyx"
  verkleinere "$TMP/z$n.lyx" "$ROOT/build/differenz-zufall/$n.klein.lyx"
  echo "  verkleinert (build/differenz-zufall/$n.klein.lyx):"; sed 's/^/    /' "$ROOT/build/differenz-zufall/$n.klein.lyx"
done < "$TMP/erg"
[ $ab = 0 ] && ok "$ANZAHL Programme ab Startwert $VON auf allen Zielen gleich"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
