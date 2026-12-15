#!/usr/bin/env bash
# tests/rt_numa_3010_test.sh -- NUMA: Knotenerkennung, Zuordnung Arbeiter->Knoten, mbind (#3010, #3015).
#
# Ehrlich benannt: die WIRKUNG der Bindung (weniger Fernspeicherzugriffe) ist auf
# Mehrknotenhardware gemessen nicht geprueft. Hier geprueft sind:
#   1. Zuordnung CPU -> Knoten gegen einen nachgebauten Baum mit zwei Knoten (Wert-Test).
#   2. Zuordnung Arbeiter -> Knoten im Pool gegen denselben Baum (welcher Arbeiter welcher Knoten).
#      Fehlt ein Knoten im echten Kernel, zaehlt der Pool die gescheiterten mbind-Aufrufe
#      (Kernel-Fehler, nicht verschluckt): die Zahl wird gegen die Arbeiter auf diesen Knoten geprueft.
#   3. mbind/get_mempolicy gegen den ECHTEN Kernel: Richtlinie vor und nach MPOL_BIND.
#      Ein nicht vorhandener Knoten muss -EINVAL (-22) liefern.
#   4. Einknotenmaschine (echter Baum mit einem Knoten): kein Pool-Bindung, alle Knoten -1,
#      Fehlerzahl 0 (No-op).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
wert() { printf '%s\n' "$1" | sed -n "s/^$2=//p" | head -1; }

if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_numa_3010_probe.lyx" -o "$TMP/p" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "uebersetzt"

REAL=0
for d in /sys/devices/system/node/node[0-9]*; do [ -d "$d" ] && REAL=$((REAL+1)); done

# Nachgebauter Baum: Knoten 0 = CPU 0-3, Knoten 1 = CPU 4-7
W="$TMP/numa2"; mkdir -p "$W/node0" "$W/node1"
echo "0-3" > "$W/node0/cpulist"; echo "4-7" > "$W/node1/cpulist"

# 1. Karte
K="$("$TMP/p" karte "$W")"
if [ "$(wert "$K" knoten)" = "2" ] && [ "$(wert "$K" cpu0)" = "0" ] && [ "$(wert "$K" cpu3)" = "0" ] \
   && [ "$(wert "$K" cpu4)" = "1" ] && [ "$(wert "$K" cpu7)" = "1" ] && [ "$(wert "$K" cpu8)" = "-1" ]; then
  ok "Karte aus nachgebautem Baum: 2 Knoten, CPU 0-3 -> 0, 4-7 -> 1, CPU 8 unbekannt (-1)"
else nok "Karte: $(printf '%s' "$K" | tr '\n' ' ')"; fi

# 2. Pool-Zuordnung gegen den nachgebauten Baum: jeder Arbeiter auf dem Knoten seiner CPU
NW=$(nproc); [ "$NW" -gt 8 ] && NW=8   # CI-Laeufer: 4 vCPUs; RtStartMit(8) wuerde dort scheitern
P="$("$TMP/p" pool "$W" "$NW")"
ZUO=1; N1=0; ZEILEN=0
while IFS= read -r z; do
  case "$z" in w[0-9]*) ;; *) continue;; esac
  ZEILEN=$((ZEILEN+1))
  cpu="$(printf '%s' "$z" | sed -n 's/.*cpu=\([-0-9]*\).*/\1/p')"
  kn="$(printf '%s' "$z" | sed -n 's/.* kn=\([-0-9]*\).*/\1/p')"
  erw=$([ "$cpu" -lt 4 ] && echo 0 || echo 1)
  [ "$kn" = "$erw" ] || ZUO=0
  [ "$kn" = "1" ] && N1=$((N1+1))
done <<< "$P"
if [ "$ZEILEN" = "$NW" ] && [ "$ZUO" = 1 ]; then ok "Arbeiter -> Knoten: alle $NW Arbeiter auf dem Knoten ihrer CPU (0-3 -> 0, 4-7 -> 1)"
else nok "Arbeiter -> Knoten: $ZEILEN Zeilen, Zuordnung falsch: $(printf '%s' "$P" | tr '\n' ' ')"; fi

FEHLER="$(wert "$P" fehler)"
if [ "$REAL" -eq 1 ]; then ERW_F="$N1"; else ERW_F=0; fi
if [ "$FEHLER" = "$ERW_F" ]; then ok "mbind-Fehler im Pool: $FEHLER = Arbeiter auf Knoten ohne echte Hardware ($ERW_F), nicht verschluckt"
else nok "mbind-Fehler im Pool: $FEHLER, erwartet $ERW_F (echte Knoten: $REAL)"; fi

# 3. mbind gegen den echten Kernel
H="$("$TMP/p" host)"
if [ "$(wert "$H" vor)" = "0" ] && [ "$(wert "$H" rc0)" = "0" ] && [ "$(wert "$H" nach)" = "2" ]; then
  ok "mbind(MPOL_BIND, Knoten 0): Richtlinie vorher 0, nachher 2 (MPOL_BIND), rc 0"
else nok "mbind Knoten 0: $(printf '%s' "$H" | tr '\n' ' ')"; fi
if [ "$REAL" -eq 1 ]; then
  if [ "$(wert "$H" rc1)" = "-22" ]; then ok "mbind auf Knoten 1 ohne Hardware: -EINVAL (-22), nicht verschluckt"
  else nok "mbind Knoten 1: rc=$(wert "$H" rc1), erwartet -22"; fi
else
  echo "UEBERSPRUNGEN mbind auf Knoten 1 mit Fehler: Maschine hat $REAL echte Knoten"
fi

# 4. Einknotenmaschine: No-op
if [ "$REAL" -eq 1 ]; then
  F="$("$TMP/p" frei)"
  if printf '%s\n' "$F" | grep -q '^w[0-3] kn=-1$' && [ "$(wert "$F" fehler)" = "0" ]; then
    ok "Einknotenmaschine: alle Arbeiter ohne Bindung (kn=-1), Fehlerzahl 0 (No-op)"
  else nok "Einknotenmaschine: $(printf '%s' "$F" | tr '\n' ' ')"; fi
else
  echo "UEBERSPRUNGEN No-op-Test: Maschine hat $REAL Knoten, der Fall ist hier nicht gegeben"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
