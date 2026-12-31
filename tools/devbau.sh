#!/usr/bin/env bash
# tools/devbau.sh [AUSGABE] -- Entwicklungsbau von lyxc, der src/codegen_x86
# als vorgebaute Unit wiederverwendet (#4151 Schritt 4). Vorgabe fuer AUSGABE:
# build/devbau/lyxc. Das Ergebnis ist KEIN Release-Artefakt: Fixpunkt,
# `make singularity` und Nachweise bleiben volle Quellbauten.
#
# Schluessel: Compiler, Bauoptionen und jede Quelle der Importhuelle von
# codegen_x86. Kein passender Eintrag -> Unit neu bauen (kostet einmal mehr
# als ein Quellbau). Jeder Fehler auf dem Unit-Weg -> Quellbau.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
LYXC="${LYXC:-$ROOT/lyxc}"
AUS="${1:-build/devbau/lyxc}"
CACHE=build/devbau/units
UNIT=src/codegen_x86
OPT="--std-path=. --with-objcode"
mkdir -p "$CACHE" "$(dirname "$AUS")"
AUS="$(realpath "$AUS")"

quellbau() { echo "devbau: $1 -- baue aus den Quellen" >&2; exec "$LYXC" src/lyxc.lyx -o "$AUS"; }

# Importhuelle: Breitensuche ueber `import a.b` -> a/b.lyx
huelle="$UNIT.lyx"; offen="$UNIT.lyx"
while [ -n "$offen" ]; do
  neu=""
  for m in $(sed -nE 's/^[[:space:]]*import[[:space:]]+([A-Za-z0-9_.]+).*/\1/p' $offen | sort -u); do
    f="${m//.//}.lyx"
    [ -f "$f" ] || quellbau "Import $m ohne Quelle"
    case " $huelle " in *" $f "*) ;; *) huelle="$huelle $f"; neu="$neu $f" ;; esac
  done
  offen="$neu"
done
key="$( { echo "$OPT"; sha256sum < "$LYXC"; sha256sum $huelle; } | sha256sum | cut -c1-32)"
lyu="$CACHE/$key.lyu"

if [ -s "$lyu" ]; then
  echo "devbau: Unit wiederverwendet ($key)"
else
  echo "devbau: Unit neu gebaut ($key)"
  "$LYXC" $OPT --compile-unit "$UNIT.lyx" -o "$lyu.$$" > "$CACHE/unit.log" 2>&1 || quellbau "Unit-Bau fehlgeschlagen ($CACHE/unit.log)"
  mv "$lyu.$$" "$lyu"
fi

# Schattenbaum: derselbe src-Baum, nur die Unit als .lyu statt .lyx (der
# Aufloeser nimmt sonst immer die Quelle).
S="$(mktemp -d build/devbau/baum.XXXXXX)"; trap 'rm -rf "$S"' EXIT
mkdir "$S/src"
ln -s "$ROOT"/src/* "$S/src/"
ln -s "$ROOT/std" "$ROOT/data" "$S/"
rm "$S/$UNIT.lyx"
cp "$lyu" "$S/$UNIT.lyu"
if ! (cd "$S" && "$LYXC" --std-path=. src/lyxc.lyx -o "$AUS" > "$ROOT/$CACHE/bau.log" 2>&1); then
  rm -rf "$S" "$lyu"
  quellbau "Bau mit Unit fehlgeschlagen ($CACHE/bau.log)"
fi
