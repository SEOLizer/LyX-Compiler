#!/usr/bin/env bash
# tests/kombi_test.sh — #3497: Sprachmerkmale paarweise (tests/kombi/).
# 1. Waechter ueber tests/kombi/matrix.tsv: keine Zelle leer.
# 2. Jede Zelle im Differenzlaeufer (x86-64/arm64/riscv, -O0/-O2).
# Die Modul-Zellen importieren tests/kombi/einheiten.
# 3. tests/kombi/bekannt/: Kleinstfaelle offener Defekte. Sie MUESSEN rot sein;
#    wird einer gruen, ist er behoben -> Datei entfernen, Zelle zurueckdrehen.
#
# KOMBI_JOBS (Vorgabe 2) parallele Laeufer; KOMBI_NUR=waechter nur Punkt 1.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
export LYXC
K="$ROOT/tests/kombi"   # Unterverzeichnisse: bekannt/, einheiten/
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

# waechter MATRIX VERZEICHNIS -> Befunde auf stdout
waechter() {
  local -A zelle; local -a m=(); local a b c i j f
  while IFS=$'\t' read -r a b c; do
    case "$a" in ''|'#'*) ;; merkmal) m+=("$b") ;; *) zelle["$a"]="$b" ;; esac
  done < "$1"
  [ ${#m[@]} -ge 2 ] || echo "keine Merkmale in der Matrix"
  for ((i=0; i<${#m[@]}; i++)); do
    for ((j=i+1; j<${#m[@]}; j++)); do
      [ -n "${zelle["${m[i]} ${m[j]}"]:-}" ] || echo "leere Zelle: ${m[i]} x ${m[j]}"
    done
  done
  for a in "${!zelle[@]}"; do
    f="${zelle[$a]}"
    case "$f" in
      "nicht sinnvoll: "?*) ;;
      *) [ -f "$2/$f" ] && [ -f "$2/${f%.lyx}.expected" ] || echo "Zelle $a: Datei fehlt: $f" ;;
    esac
  done
  for f in "$2"/*.lyx; do
    [ -e "$f" ] || continue
    grep -qP "\t${f##*/}\$" "$1" || echo "nicht in der Matrix: ${f##*/}"
  done
}

out="$(waechter "$K/matrix.tsv" "$K")"
[ -z "$out" ] && ok "Paarmatrix vollstaendig" || { echo "$out"; no "Paarmatrix"; }
# Gegenproben: eine entfernte und eine geleerte Zelle muessen gemeldet werden.
grep -vP '^gen tup\t' "$K/matrix.tsv" > "$TMP/m1"
sed 's/^\(gen kls\t\).*/\1/' "$K/matrix.tsv" > "$TMP/m2"
if waechter "$TMP/m1" "$K" | grep -q 'leere Zelle: gen x tup' && waechter "$TMP/m2" "$K" | grep -q 'leere Zelle: gen x kls'
then ok "Gegenprobe Waechter"; else no "Gegenprobe Waechter: leere Zelle nicht gemeldet"; fi

if [ "${KOMBI_NUR:-}" != waechter ]; then
  # Je Programm ein Laeufer; das Urteil ist sein Exit-Code.
  ls "$K"/*.lyx "$K"/bekannt/*.lyx | xargs -P"${KOMBI_JOBS:-2}" -I{} bash -c \
    'n="${1%.lyx}"; n="${n#"$2"/}"; bash "$3" "$1" > "$4/${n//\//_}.log" 2>&1; echo "$? $n"' _ {} "$K" \
    "$ROOT/tests/differenz_test.sh" "$TMP" > "$TMP/erg"
  gruen=0; rot=0
  while read -r rc n; do
    case "$n" in
      bekannt/*)
        if [ "$rc" != 0 ]; then rot=$((rot+1))
        else no "$n ist gruen: Defekt behoben, Eintrag entfernen und Zelle zurueckdrehen"; fi ;;
      *)
        if [ "$rc" = 0 ]; then gruen=$((gruen+1)); else no "$n"; cat "$TMP/$n.log"; fi ;;
    esac
  done < <(sort -k2 "$TMP/erg")
  # Ein leerer oder abgebrochener Lauf darf nicht gruen sein.
  soll=$(ls "$K"/*.lyx "$K"/bekannt/*.lyx | wc -l)
  [ "$(wc -l < "$TMP/erg")" = "$soll" ] && [ $gruen -gt 0 ] || no "nicht jedes Programm hat ein Urteil"
  ok "$gruen Zellen auf allen Zielen richtig, $rot bekannte Defekte (je Datei mit Issue) weiter rot"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
