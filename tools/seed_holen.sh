#!/bin/bash
# #3618: Der Seed src/lyxc_bootstrap liegt als GitHub-Release-Asset, nicht mehr
# im Baum. Im Repo steht nur seine Pruefsumme; der Asset-Name enthaelt sie, Assets
# werden nie ueberschrieben, also bleibt jeder Stand baubar.
#
#   bash tools/seed_holen.sh [BAUM]     (Vorgabe: der Baum dieses Skripts)
#
# Ein vorhandener Seed mit richtiger Summe wird ohne Netz genommen.
# LYXC_SEED_URL setzt die Basis-Adresse (Spiegel, Test).
set -eu
ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
SEED="$ROOT/src/lyxc_bootstrap"
URL="${LYXC_SEED_URL:-https://github.com/SEOLizer/LyX-Compiler/releases/download/seed}"
SOLL="$(awk '{print $1}' "$SEED.sha256")"
[ "${#SOLL}" = 64 ] || { echo "seed_holen: keine Pruefsumme in $SEED.sha256" >&2; exit 1; }
summe() { sha256sum < "$1" | awk '{print $1}'; }

if [ -e "$SEED" ]; then
  IST="$(summe "$SEED")"
  if [ "$IST" = "$SOLL" ]; then [ -x "$SEED" ] || chmod +x "$SEED"; exit 0; fi
  # Ersetzt wird nur ein frueher eingecheckter Seed (nach git pull/checkout). Ein
  # frisch verankerter, noch nicht eingetragener darf nicht verloren gehen.
  if ! git -C "$ROOT" log --all -p --format= -- src/lyxc_bootstrap.sha256 2>/dev/null | grep -q "^[-+]$IST "; then
    echo "seed_holen: $SEED passt nicht zu $SEED.sha256 (ist $IST, soll $SOLL)." >&2
    echo "  Neu verankert: sha256sum src/lyxc_bootstrap > src/lyxc_bootstrap.sha256" >&2
    echo "  Verwerfen:     rm src/lyxc_bootstrap" >&2
    exit 1
  fi
fi

TMP="$(mktemp "$SEED.tmp.XXXXXX")"
trap 'rm -f "$TMP"' EXIT
curl -fsSL --retry 3 -o "$TMP" "$URL/lyxc_bootstrap-$SOLL" ||
  { echo "seed_holen: Download fehlgeschlagen: $URL/lyxc_bootstrap-$SOLL" >&2; exit 1; }
IST="$(summe "$TMP")"
[ "$IST" = "$SOLL" ] ||
  { echo "seed_holen: PRUEFSUMME FALSCH: geladen $IST, erwartet $SOLL. Nichts uebernommen." >&2; exit 1; }
chmod 755 "$TMP"
mv "$TMP" "$SEED"
echo "seed_holen: $SEED geladen ($SOLL)"
