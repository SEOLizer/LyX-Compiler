#!/usr/bin/env bash
# tests/rt_cgroup_v1_3010_test.sh -- cgroup v1 und v2 in std.cpu.limits / std.rt.topology (#3010).
#
# Der Test baut einen cgroup-Baum nach, so wie der Kernel ihn fuer v1 und v2 anlegt
# (v1: Datei unter <wurzel>/<controllerfeld>/<pfad>/, Pfad aus der cpu-Zeile von
# /proc/self/cgroup), und laesst die Probe gegen diesen Baum laufen. Erwartet wird
# der WERT: 150000/100000 ergibt 2 Arbeiter (aufgerundet), "-1" ergibt die Zahl der
# erlaubten CPUs (nproc), nicht 1.
# Der v1-Fall "-1" war vorher rot: CpuSysfsZahl ueberlas das Minuszeichen und
# machte aus "unbegrenzt" eine Quota von 1 Kern.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" "$ROOT/tests/rt_cgroup_v1_3010_probe.lyx" -o "$TMP/p" ) > "$TMP/b.log" 2>&1; then
  nok "Probe uebersetzt nicht: $(grep -m1 -i error "$TMP/b.log")"
  echo "--- $PASS PASS, $FAIL FAIL"; exit 1
fi
ok "uebersetzt"

NPROC="$(nproc)"
W="$TMP/cg"
# Baumfuehrer: schreibt eine Datei unter $W/<dir>/<pfad>/<datei> und die /proc-Zeile.
datei() { mkdir -p "$1"; printf '%s\n' "$2" > "$1/$3"; }

# A. v1, Controllerfeld "cpu,cpuacct", Pfad /lyx/test, Quota 150000/100000 -> 2
rm -rf "$W"; datei "$W/cpu,cpuacct/lyx/test" 150000 cpu.cfs_quota_us; datei "$W/cpu,cpuacct/lyx/test" 100000 cpu.cfs_period_us
printf '4:memory:/x\n3:cpu,cpuacct:/lyx/test\n1:name=systemd:/x\n' > "$TMP/proc_a"
AUS="$("$TMP/p" "$W" "$TMP/proc_a" 2>&1)"
if [ "$(printf '%s\n' "$AUS" | sed -n 's/^nutz=//p')" = "2" ] && [ "$(printf '%s\n' "$AUS" | sed -n 's/^grund=//p')" = "cgroup-quota" ]; then
  ok "v1 150000/100000 mit cpu,cpuacct: 2 Arbeiter (1,5 aufgerundet), Grund cgroup-quota"
else nok "v1 150000/100000: $(printf '%s\n' "$AUS" | tr '\n' ' ')"; fi

# B. v1, Quota -1 (unbegrenzt): keine Quota, Zahl = erlaubte CPUs (nicht 1)
rm -rf "$W"; datei "$W/cpu,cpuacct/lyx/test" -1 cpu.cfs_quota_us; datei "$W/cpu,cpuacct/lyx/test" 100000 cpu.cfs_period_us
AUS="$("$TMP/p" "$W" "$TMP/proc_a" 2>&1)"
if [ "$(printf '%s\n' "$AUS" | sed -n 's/^nutz=//p')" = "$NPROC" ] && [ "$(printf '%s\n' "$AUS" | sed -n 's/^grund=//p')" != "cgroup-quota" ]; then
  ok "v1 Quota -1 (unbegrenzt): $NPROC Arbeiter = erlaubte CPUs, keine Quota-Grenze"
else nok "v1 Quota -1: $(printf '%s\n' "$AUS" | tr '\n' ' ') (erwartet nproc=$NPROC)"; fi

# C. v1, Quota 50000/100000 (halber Kern) -> 1 (aufgerundet), Grund cgroup-quota
rm -rf "$W"; datei "$W/cpu,cpuacct/lyx/test" 50000 cpu.cfs_quota_us; datei "$W/cpu,cpuacct/lyx/test" 100000 cpu.cfs_period_us
AUS="$("$TMP/p" "$W" "$TMP/proc_a" 2>&1)"
if [ "$(printf '%s\n' "$AUS" | sed -n 's/^nutz=//p')" = "1" ]; then ok "v1 50000/100000 (halber Kern): 1 Arbeiter"
else nok "v1 50000/100000: $(printf '%s\n' "$AUS" | tr '\n' ' ')"; fi

# D. v1, cgroup-Wurzel "/" (Pfad fehlt in der Zeile): Datei direkt im Controllerverzeichnis -> 3 (2,5 aufgerundet)
rm -rf "$W"; datei "$W/cpu,cpuacct" 250000 cpu.cfs_quota_us; datei "$W/cpu,cpuacct" 100000 cpu.cfs_period_us
printf '3:cpu,cpuacct:/\n' > "$TMP/proc_d"
AUS="$("$TMP/p" "$W" "$TMP/proc_d" 2>&1)"
if [ "$(printf '%s\n' "$AUS" | sed -n 's/^nutz=//p')" = "3" ]; then ok "v1 Wurzel-cgroup 250000/100000: 3 Arbeiter (2,5 aufgerundet)"
else nok "v1 Wurzel-cgroup: $(printf '%s\n' "$AUS" | tr '\n' ' ')"; fi

# E. v2 gewinnt, wenn cpu.max da ist (1 Kern), auch wenn v1-Dateien mehr sagen (1,5)
rm -rf "$W"; datei "$W/lyx/v2" "100000 100000" cpu.max; datei "$W/cpu,cpuacct/lyx/test" 150000 cpu.cfs_quota_us; datei "$W/cpu,cpuacct/lyx/test" 100000 cpu.cfs_period_us
printf '0::/lyx/v2\n3:cpu,cpuacct:/lyx/test\n' > "$TMP/proc_e"
AUS="$("$TMP/p" "$W" "$TMP/proc_e" 2>&1)"
if [ "$(printf '%s\n' "$AUS" | sed -n 's/^nutz=//p')" = "1" ]; then ok "v2 cpu.max 100000/100000 gewinnt vor v1: 1 Arbeiter"
else nok "v2 vor v1: $(printf '%s\n' "$AUS" | tr '\n' ' ')"; fi

# F. Kein Quelldatei (cpu-Zeile da, Dateien fehlen): keine erfundene Quota -> Zahl = erlaubte CPUs
rm -rf "$W"; mkdir -p "$W"
AUS="$("$TMP/p" "$W" "$TMP/proc_a" 2>&1)"
if [ "$(printf '%s\n' "$AUS" | sed -n 's/^nutz=//p')" = "$NPROC" ]; then ok "ohne Quelldatei: $NPROC Arbeiter, keine erfundene Quota"
else nok "ohne Quelldatei: $(printf '%s\n' "$AUS" | tr '\n' ' ')"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
