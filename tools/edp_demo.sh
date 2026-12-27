#!/usr/bin/env bash
# #3759 (EDP-09): Demo mit vier Builds (Konzept Abschnitt 19).
#   tools/edp_demo.sh [ausgabeverzeichnis]
# Exit 0 nur, wenn alle vier Builds sich wie beschrieben verhalten.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
AUS="${1:-$(mktemp -d)}"; mkdir -p "$AUS"; AUS="$(cd "$AUS" && pwd)"
DEMO="$ROOT/examples/edp/demo"
P="$ROOT/tools/evidence_check.py"
FEHLER=0
cd "$AUS" || exit 1
{
  echo "lyxc: $("$LYXC" --version 2>&1 | head -1)"
  echo "compilercommit: ${COMMIT:-$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unbekannt)}"
  echo "zielprofil: linux-x86_64 (x86_64-linux-sysv)"
} > protokoll.txt
schritt() { echo; echo "== $*"; }
lauf() { echo "\$ $*" | tee -a protokoll.txt; timeout 600 "$@" > log 2>&1; local rc=$?; cat log >> protokoll.txt; echo "rc=$rc" >> protokoll.txt; return $rc; }
bau() { cp "$DEMO/$1" app.lyx; cp app.lyx "quelle_$1"; lauf "$LYXC" "--std-path=$ROOT" app.lyx -o app --evidence-report "${1%.lyx}.json"; }
frei() { lauf python3 -I "$P" "$1" app --release "$DEMO/richtlinie.json" -- "$LYXC" "--std-path=$ROOT" app.lyx; }
pruefe() { if [ "$2" = 0 ]; then echo "OK   $1"; else echo "FAIL $1"; sed 's/^/     /' log | head -5; FEHLER=1; fi; }

schritt "Build 1: gueltig"
bau v1_gueltig.lyx && frei v1_gueltig.json && grep -q '^OK ' log; pruefe "Build 1 freigegeben" $?

schritt "Build 2: versteckter Bibliotheksaufruf"
! bau v2_versteckt.lyx && grep -q 'LYX-PERF-002.*no_heap.*skaliere' log; pruefe "Build 2 abgewiesen, Pfad genannt" $?

schritt "Build 3: geaenderte Implementierung, alter Bericht"
cp "$DEMO/v3_geaendert.lyx" app.lyx
! frei v1_gueltig.json && grep -q 'LYX-EVID-005' log; pruefe "alter Nachweis ungueltig" $?

schritt "Build 4: korrigiert"
bau v4_korrigiert.lyx && frei v4_korrigiert.json && grep -q '^OK ' log; pruefe "Build 4 mit neuem Bericht freigegeben" $?

echo; echo "Quellen, Berichte und Befehle: $AUS (protokoll.txt)"
exit $FEHLER
