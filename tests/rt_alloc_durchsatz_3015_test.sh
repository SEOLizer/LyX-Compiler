#!/usr/bin/env bash
# tests/rt_alloc_durchsatz_3015_test.sh -- Durchsatzmessung des Allokators: Korrektheit (#3015).
#
# Geprueft wird der WERT bei vier Budgetstufen: die wirksame Blockgroesse entspricht der
# Regel, und jeder der 200000 Bloecke behaelt seinen Inhalt (Pruefsumme = N(N-1)/2).
# Dazu: Riesenseiten-Schwelle (AnonHugePages ueber/unter 2 MiB), Zielweiche lyxos.
# Die Geschwindigkeit selbst ist KEIN Urteil dieses Tests (Zeiturteile: tools/alloc_durchsatz.sh
# und tools/alloc_huge_ab.sh, auf ruhiger Maschine).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac   # Probe-Build wechselt das Verzeichnis
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -f "$TMP"/* 2>/dev/null; rmdir "$TMP" 2>/dev/null' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
wert() { printf '%s\n' "$1" | sed -n "s/^$2=//p" | head -1; }

if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_alloc_durchsatz_3015_probe.lyx" -o "$TMP/p" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "uebersetzt"

N=200000; SUMME=$(( N * (N - 1) / 2 ))
# Budget (Bytes), wirksame Blockgroesse nach der Regel (Budget / (256 * 8), begrenzt auf 64 KiB .. 4 MiB)
for paar in "16777216 65536" "268435456 131072" "2147483648 1048576" "8589934592 4194304"; do
  set -- $paar
  AUS="$("$TMP/p" "$1" 8 "$N" 1 2>&1)"
  if [ "$(wert "$AUS" wirk)" = "$2" ] && [ "$(wert "$AUS" summe)" = "$SUMME" ]; then
    ok "Budget $1 B, 8 Arbeiter: Block $2 B, 200000 Bloecke, Pruefsumme $SUMME"
  else
    nok "Budget $1 B: wirk=$(wert "$AUS" wirk) summe=$(wert "$AUS" summe), erwartet $2 / $SUMME"
  fi
done

# Zielweiche: std.alloc ruft sys_madvise nur fuer Linux-Ziele. Ein lyxos-Programm mit
# std.alloc muss weiterhin uebersetzen (sonst scheitert jedes lyxos-Programm mit Allokator).
printf 'import std.alloc;\nfn main(argc: int64, argv: pchar): int64 {\n  var p: int64 = alloc(64);\n  poke64(p, 7);\n  return 0;\n}\n' > "$TMP/ly.lyx"
if ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" --target=lyxos "$TMP/ly.lyx" -o "$TMP/ly" ) > "$TMP/ly.log" 2>&1; then
  ok "std.alloc fuer --target=lyxos uebersetzt (kein sys_madvise im lyxos-Zweig)"
else nok "std.alloc fuer --target=lyxos: $(grep -m1 -i error "$TMP/ly.log")"; fi

# Riesenseiten (#3015, Abnahme 3): Schwelle 2 MiB (APOOL_HUGE_MIN), Messung ueber smaps_rollup.
# Host mit THP "never": uebersprungen mit Grund, nicht als erfuellt gezaehlt.
THP="$(cat /sys/kernel/mm/transparent_hugepage/enabled 2>/dev/null)"
if [ -z "$THP" ] || printf '%s' "$THP" | grep -q '\[never\]'; then
  echo "UEBERSPRUNGEN Riesenseiten: THP ist '${THP:-nicht lesbar}' (nicht madvise/always)"
else
  H_AN="$("$TMP/p" 8589934592 8 "$N" 1 2>&1)"; H_AUS="$("$TMP/p" 8589934592 8 "$N" 0 2>&1)"
  K_AN="$(wert "$H_AN" anon_huge_kb)"; K_AUS="$(wert "$H_AUS" anon_huge_kb)"
  R_AN="$(wert "$H_AN" rss_kb)"; R_AUS="$(wert "$H_AUS" rss_kb)"
  BLOCK_KB=4096
  if [ "${K_AN:-0}" -ge 2048 ] && [ "${K_AUS:-1}" -eq 0 ]; then
    ok "oberhalb der Schwelle (Block 4 MiB): AnonHugePages mit Hinweis ${K_AN} kB, ohne ${K_AUS} kB"
  else nok "oberhalb: AnonHugePages mit ${K_AN:-?} kB, ohne ${K_AUS:-?} kB (erwartet >= 2048 und 0)"; fi
  if [ $(( ${R_AN:-0} - ${R_AUS:-0} )) -le "$BLOCK_KB" ]; then
    ok "oberhalb: RSS-Mehrbedarf $(( ${R_AN:-0} - ${R_AUS:-0} )) kB <= ein Block (${BLOCK_KB} kB)"
  else nok "oberhalb: RSS mit ${R_AN} kB, ohne ${R_AUS} kB: Mehrbedarf groesser als ein Block"; fi
  U_AN="$("$TMP/p" 2147483648 8 "$N" 1 2>&1)"
  KU="$(wert "$U_AN" anon_huge_kb)"; RU="$(wert "$U_AN" rss_kb)"
  U_AUS="$("$TMP/p" 2147483648 8 "$N" 0 2>&1)"; RUA="$(wert "$U_AUS" rss_kb)"
  if [ "${KU:-1}" -eq 0 ]; then ok "unterhalb der Schwelle (Block 1 MiB): kein Riesenseiten-Hinweis, AnonHugePages 0 kB"
  else nok "unterhalb: AnonHugePages ${KU} kB (erwartet 0, Block < 2 MiB)"; fi
  if [ $(( ${RU:-0} - ${RUA:-0} )) -le 1024 ] && [ $(( ${RUA:-0} - ${RU:-0} )) -le 1024 ]; then
    ok "unterhalb: RSS mit ${RU} kB, ohne ${RUA} kB (Abweichung <= 1 MB)"
  else nok "unterhalb: RSS mit ${RU} kB, ohne ${RUA} kB: Abweichung > 1 MB"; fi
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
