#!/usr/bin/env bash
# tests/rt_alloc_chunk_3015_test.sh -- Blockgroesse des Allokators nach Budget (#3015, Teil).
#
# Regel (std/rt/speicher.lyx, RtBlockgroesse): Budget / (256 * Arbeiter), begrenzt auf
# [64 KiB, 4 MiB] durch AllocChunkSetzen. Geprueft wird der WERT der Regel und die
# WIRKUNG im Allokator: 256 Allokationen zu 4096 Bytes; ein Blockwechsel zeigt sich als
# Adrungssprung. Kleines Budget -> kleine Bloecke -> viele Sprunge; grosses -> wenig.
# Vorher war die Blockgroesse fest 1 MiB, also fuer jedes Budget gleich.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_alloc_chunk_3015_probe.lyx" -o "$TMP/p" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "uebersetzt"

wert() { printf '%s\n' "$1" | sed -n "s/^$2=//p"; }

# Regel und Wirkung, je Fall: Budget, Arbeiter, erwartete Regel, erwartete Wirkung.
# Ergebnis der Sprungzahl in SPR (kein Subshell, sonst zaehlen PASS/FAIL nicht mit).
SPR=0
pruefe() {
  local bud="$1" n="$2" erw_regel="$3" erw_wirk="$4"
  local aus; aus="$("$TMP/p" "$bud" "$n" 2>&1)"
  SPR="$(wert "$aus" spruenge)"
  if [ "$(wert "$aus" regel)" = "$erw_regel" ] && [ "$(wert "$aus" wirk)" = "$erw_wirk" ]; then
    ok "Budget $bud, $n Arbeiter: Regel $erw_regel, wirksam $erw_wirk (Sprunge $SPR)"
  else
    nok "Budget $bud, $n Arbeiter: regel=$(wert "$aus" regel) wirk=$(wert "$aus" wirk), erwartet $erw_regel/$erw_wirk"
  fi
}

# 16 MiB / 8 Arbeiter = 8192 -> Untergrenze 64 KiB. 16 Bloecke fuer 1 MiB -> 15 Sprunge.
pruefe 16777216 8 8192 65536; S16=$SPR
# 256 MiB / 8 = 131072 (128 KiB). 8 Bloecke -> 7 Sprunge.
pruefe 268435456 8 131072 131072; S256=$SPR
# 2 GiB / 8 = 1 MiB (die bisherige Vorgabe). 1 Block -> 0 Sprunge.
pruefe 2147483648 8 1048576 1048576; S2G=$SPR
# 64 GiB / 8 = 32 MiB, gedeckelt auf 4 MiB.
pruefe 68719476736 8 33554432 4194304

if [ "$S16" -gt "$S256" ] && [ "$S256" -gt "$S2G" ]; then
  ok "Blockwechsel wachsen mit kleinem Budget: $S16 > $S256 > $S2G Sprunge"
else
  nok "Blockwechsel nicht monoton: $S16, $S256, $S2G"
fi

# Ohne Budget (0): Vorgabe 1 MiB bleibt.
AUS="$("$TMP/p" 0 8 2>&1)"
if [ "$(wert "$AUS" regel)" = "0" ] && [ "$(wert "$AUS" wirk)" = "1048576" ]; then ok "ohne Budget: Vorgabe 1 MiB bleibt"
else nok "ohne Budget: $(printf '%s' "$AUS" | tr '\n' ' ')"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
