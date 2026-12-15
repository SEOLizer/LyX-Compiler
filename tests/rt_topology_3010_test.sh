#!/usr/bin/env bash
# tests/rt_topology_3010_test.sh -- std.rt.topology (#3010, Teil).
#
# Geprueft wird die WIRKUNG, jeweils gegen eine unabhaengige Quelle:
#   1. ohne Einschraenkung         RtNutzbareKerne == GetLogicalCores (Hardware)
#   2. taskset -c 0,1              RtNutzbareKerne == 2, Grund "affinitaet"
#   3. systemd-run CPUQuota=150%   RtNutzbareKerne == 2 (1,5 aufgerundet), Grund "cgroup-quota"
#   4. SMT-Geschwister von cpu0    gleich der Gruppe aus lscpu -p (CORE-Spalte)
#   5. Zeilenlaenge L1             gleich getconf LEVEL1_DCACHE_LINESIZE
#   6. Fehlende Ebene              RtCacheGroesse(99) == -1 (kein Default)
# Fall 3 ueberspringt, wenn systemd-run keine Quota setzen kann (kein Nachweis).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/p.lyx" <<'EOF'
unit main;
import std.io;
import std.systeminfo;
import std.rt.topology;
fn main(): int64 {
  PrintLn("nutz=" + IntToStr(RtNutzbareKerne()));
  PrintStr("grund="); PrintStrLn(RtNutzbareKerneGrund());
  PrintLn("hw=" + IntToStr(GetLogicalCores()));
  PrintStr("sib0="); PrintStrLn(RtKernGeschwister(0));
  PrintLn("zeile=" + IntToStr(RtZeilenlaenge()));
  PrintLn("l1=" + IntToStr(RtCacheGroesse(1)));
  PrintLn("fehlt=" + IntToStr(RtCacheGroesse(99)));
  return 0;
}
EOF

if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/p" ) > "$TMP/b.log" 2>&1; then
  nok "uebersetzt: $(grep -m1 -i 'error' "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "uebersetzt"

hol() { printf '%s\n' "$AUS" | sed -n "s/^$1=//p" | head -1; }

AUS="$(timeout 20 "$TMP/p" 2>&1)"
NUTZ="$(hol nutz)"; HW="$(hol hw)"
if [ -n "$NUTZ" ] && [ "$NUTZ" = "$HW" ] && [ "$(hol grund)" = "hardware" ]; then
  ok "ohne Einschraenkung: $NUTZ Arbeiter = GetLogicalCores ($HW), Grund hardware"
else
  nok "ohne Einschraenkung: nutz=$NUTZ hw=$HW grund=$(hol grund)"
fi

AUS="$(timeout 20 taskset -c 0,1 "$TMP/p" 2>&1)"
if [ "$(hol nutz)" = "2" ] && [ "$(hol grund)" = "affinitaet" ]; then
  ok "taskset -c 0,1: 2 Arbeiter (nicht $(hol hw)), Grund affinitaet"
else
  nok "taskset -c 0,1: nutz=$(hol nutz) grund=$(hol grund), erwartet 2/affinitaet"
fi

if AUS="$(timeout 60 systemd-run --user --scope -q -p CPUQuota=150% "$TMP/p" 2>&1)"; then
  if [ "$(hol nutz)" = "2" ] && [ "$(hol grund)" = "cgroup-quota" ]; then
    ok "CPUQuota=150%: 1,5 Kerne aufgerundet auf 2, Grund cgroup-quota"
  else
    nok "CPUQuota=150%: nutz=$(hol nutz) grund=$(hol grund), erwartet 2/cgroup-quota"
  fi
else
  echo "UEBERSPRUNGEN CPUQuota=150%: systemd-run --user --scope liefert keine Quota auf dieser Maschine"
fi

# SMT-Geschwister: unabhaengig aus lscpu -p, Spalten CPU,CORE.
ERW="$(lscpu -p=CPU,CORE 2>/dev/null | grep -v '^#' | awk -F, '$2==C{print $1}' C="$(lscpu -p=CPU,CORE | grep -v '^#' | awk -F, '$1==0{print $2}')" | sort -n | paste -sd, -)"
# Der Kernel schreibt benachbarte Geschwister als Bereich ("0-1", thread_siblings_list), lscpu als
# Liste ("0,1"). Gleiche Menge, andere Schreibweise -> beide vor dem Vergleich zu "0,1" ausschreiben
# (auf dem CI-Laeufer sind die Geschwister benachbart, am Entwicklungsrechner 0 und 4).
SIB="$(hol sib0 | tr ',' '\n' | awk -F- 'NF==2{for(i=$1;i<=$2;i++)print i;next}{print}' | sort -n | paste -sd, -)"
if [ -n "$ERW" ] && [ "$SIB" = "$ERW" ]; then
  ok "SMT-Geschwister von cpu0: '$SIB' gleich lscpu-Gruppe"
else
  nok "SMT-Geschwister von cpu0: '$SIB' statt lscpu '$ERW'"
fi

GC="$(getconf LEVEL1_DCACHE_LINESIZE 2>/dev/null)"
if [ -n "$GC" ] && [ "$GC" -gt 0 ] && [ "$(hol zeile)" = "$GC" ]; then
  ok "Zeilenlaenge L1: $GC Byte, gleich getconf"
else
  nok "Zeilenlaenge L1: $(hol zeile) statt getconf '$GC'"
fi

if [ "$(hol fehlt)" = "-1" ]; then ok "fehlende Cacheebene liefert -1 und keinen Default"
else nok "fehlende Cacheebene: $(hol fehlt), erwartet -1"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
