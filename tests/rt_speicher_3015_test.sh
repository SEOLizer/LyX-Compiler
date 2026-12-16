#!/usr/bin/env bash
# tests/rt_speicher_3015_test.sh -- Speicherbudget, RSS, Riesenseiten, Rueckgabe bei Druck (#3015, Teil).
#
# Abnahme (Teilmenge von #3015, je Zeile ein Nachweis):
#   1. Budget ohne Deckel = MemAvailable (unabhaengig aus /proc/meminfo)
#   2. Budget unter MemoryMax=256M = 268435456 (memory.max des Scopes)
#   3. RSS gegen VmRSS aus /proc/self/status (Abweichung <= 2 Seiten), nach 0/64/256 MB.
#   4. Riesenseiten A/B: mit MADV_HUGEPAGE AnonHugePages > 0, ohne = 0 (smaps_rollup)
#   5. Druck unter 256-MB-Deckel ohne Swap: ohne Freigabe toetet der Kernel den Lauf
#      (rc 137), mit RtFreigeben bei RtDruck()==1 laeuft er durch (rc 0)
# NICHT hier: NUMA (eigener Test, siehe #3010/#3015), Nachschubgroesse der Allokatoren
# nach Budget (eigener Test). Ueberspringt, wenn systemd-run keinen
# MemoryMax-Scope setzen kann.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

PROBE="$TMP/probe"
if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_speicher_3015_probe.lyx" -o "$PROBE" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
wert() { sed -n "s/^$1=\(.*\)/\1/p" | head -1; }

# 1. Budget ohne Deckel
INFO="$("$PROBE" info)"
BUD="$(printf '%s\n' "$INFO" | wert budget)"
MEMAV_KB="$(awk '/^MemAvailable:/{print $2}' /proc/meminfo)"
# MemAvailable schwankt zwischen der Messung der Probe und diesem Lesen (CI: 213 kB Unterschied
# bei 15 GB). Gleichheit auf das Byte ist keine Aussage ueber die Funktion; 1 % Abweichung schon.
DIFF=$(( BUD - MEMAV_KB * 1024 )); [ "$DIFF" -lt 0 ] && DIFF=$(( 0 - DIFF ))
if [ -n "$BUD" ] && [ "$DIFF" -le $(( MEMAV_KB * 1024 / 100 )) ]; then
  ok "Budget ohne Deckel = MemAvailable ($BUD Bytes)"
else
  # ohne cgroup-Deckel ist memory.max "max"; dann zaehlt nur MemAvailable
  nok "Budget $BUD, MemAvailable*1024 = $((MEMAV_KB * 1024))"
fi

# 2. Budget unter Deckel
if command -v systemd-run >/dev/null 2>&1 && timeout 60 systemd-run --user --scope -q -p MemoryMax=256M true 2>/dev/null; then
  BUDK="$(timeout 60 systemd-run --user --scope -q -p MemoryMax=256M "$PROBE" info | wert budget)"
  if [ "$BUDK" = "268435456" ]; then ok "Budget unter MemoryMax=256M = 268435456"
  else nok "Budget unter MemoryMax=256M: '$BUDK' (erwartet 268435456)"; fi
else
  echo "UEBERSPRUNGEN Budget unter MemoryMax: systemd-run --user --scope MemoryMax nicht verfuegbar"
fi

# 3. RSS gegen VmRSS: RtRssBytes (statm x Seitengroesse aus auxv) gegen VmRSS aus
#    /proc/self/status im selben Prozess, kurz hintereinander. Gemessen: Abweichung
#    genau eine Seite (der Puffer der Probe selbst). Toleranz: 2 Seiten. Ohne Anfassen
#    und nach 64 MB und 256 MB, damit der Abgleich mit dem Wachstum mitgeht.
SEITE_B="$(getconf PAGESIZE)"
for MB in 0 64 256; do
  AUS="$("$PROBE" rss "$MB")"
  RB="$(printf '%s\n' "$AUS" | wert rss_bytes)"
  VM="$(printf '%s\n' "$AUS" | wert vmrss_kb)"
  if [ -n "$RB" ] && [ -n "$VM" ] && [ "$VM" -gt 0 ]; then
    DIFF=$(( RB - VM * 1024 )); [ "$DIFF" -lt 0 ] && DIFF=$(( 0 - DIFF ))
    if [ "$DIFF" -le $(( 2 * SEITE_B )) ]; then
      ok "RSS gegen VmRSS nach ${MB} MB: statm=${RB} B, VmRSS=${VM} kB, Abweichung ${DIFF} B (<= 2 Seiten)"
    else
      nok "RSS gegen VmRSS nach ${MB} MB: statm=${RB} B, VmRSS=${VM} kB, Abweichung ${DIFF} B"
    fi
  else
    nok "RSS gegen VmRSS nach ${MB} MB: nicht lesbar (rss='$RB' vmrss='$VM')"
  fi
done

# 4. Riesenseiten A/B
OHNE="$("$PROBE" huge 64 ohne | wert anon_huge_kb)"
MIT="$("$PROBE" huge 64 mit | wert anon_huge_kb)"
if [ "$OHNE" = "0" ] && [ -n "$MIT" ] && [ "$MIT" -ge 32768 ]; then
  ok "Riesenseiten: ohne Hinweis ${OHNE} kB, mit MADV_HUGEPAGE ${MIT} kB (smaps_rollup)"
else
  nok "Riesenseiten: ohne ${OHNE} kB, mit ${MIT} kB (erwartet 0 und >= 32768)"
fi

# 5. Druck unter Deckel ohne Swap
if command -v systemd-run >/dev/null 2>&1 && timeout 60 systemd-run --user --scope -q -p MemoryMax=256M -p MemorySwapMax=0 true 2>/dev/null; then
  timeout 120 systemd-run --user --scope -q -p MemoryMax=256M -p MemorySwapMax=0 "$PROBE" druck 640 16 ohne > "$TMP/o.txt" 2>&1
  RCO=$?
  timeout 120 systemd-run --user --scope -q -p MemoryMax=256M -p MemorySwapMax=0 "$PROBE" druck 640 16 mit > "$TMP/m.txt" 2>&1
  RCM=$?
  if [ "$RCO" -eq 137 ]; then ok "ohne Freigabe: der Kernel toetet den Lauf (rc 137, 640 MB unter 256 MB)"
  else nok "ohne Freigabe: rc=$RCO (erwartet 137, OOM)"; fi
  if [ "$RCM" -eq 0 ] && grep -q '^fertig=40 ' "$TMP/m.txt"; then ok "mit RtFreigeben bei Druck: alle 40 Stuecke, rc 0 ($(grep '^fertig' "$TMP/m.txt"))"
  else nok "mit Freigabe: rc=$RCM, $(cat "$TMP/m.txt" | tail -1)"; fi
  # RSS am Ende (statm) unter dem Deckel: 256 MB = 256 Einheiten
  RSSM="$(sed -n 's/.*rss_mb=\([0-9][0-9]*\).*/\1/p' "$TMP/m.txt" | tail -1)"
  if [ -n "$RSSM" ] && [ "$RSSM" -lt 256 ]; then ok "RSS am Ende ${RSSM} MB unter dem 256-MB-Deckel (statm)"
  else nok "RSS am Ende ${RSSM:-?} MB, nicht unter 256 MB"; fi
else
  echo "UEBERSPRUNGEN Druck unter MemoryMax: systemd-run --user --scope MemoryMax/MemorySwapMax nicht verfuegbar"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
