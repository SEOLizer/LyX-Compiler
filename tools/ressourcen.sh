#!/usr/bin/env bash
# tools/ressourcen.sh — Ressourcenpruefung (#3509): jedes Programm mit n und 10n
# Wiederholungen (@N@ im Quelltext); Hoechstspeicher (VmHWM, auf x86 auch VmPeak) und offene
# Deskriptoren duerfen nicht mitwachsen. Nur std/alloc und Nutzerkonstrukte.
#
#   ressourcen.sh [DATEI.lyx]...        Vorgabe: tests/ressourcen/*.lyx
#   RES_N=2000  RES_ZIELE="x86 arm64 riscv"  RES_TOLERANZ=1024 (KiB)
#
# Bekannte Lecks: tests/ressourcen/bekannt.txt, "<Name> <Ziel> #Issue Grund".
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/qemu.sh"
N="${RES_N:-2000}"; TOL="${RES_TOLERANZ:-1024}"
BEKANNT="${RES_BEKANNT:-$ROOT/tests/ressourcen/bekannt.txt}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0; OK=0; BEK=0

# messen DATEI ZIEL ANZAHL -> "rc= vmpeak= vmhwm= fds="
messen() {
  local tflag="" emu=""
  case "$2" in
    arm64) tflag=--target=arm64; emu="$QEMU_ARM64" ;;
    riscv) tflag=--target=riscv; emu="$QEMU_RISCV64" ;;
  esac
  [ "$2" = x86 ] || [ -n "$emu" ] || { echo "kein qemu fuer $2"; return 1; }
  sed "s/@N@/$3/g" "$1" > "$TMP/p.lyx"
  (cd "$ROOT" && ulimit -v 8000000 && "$LYXC" --std-path="$ROOT" $tflag "$TMP/p.lyx" -o "$TMP/p") >"$TMP/p.log" 2>&1 ||
    { grep -m1 -i error "$TMP/p.log"; return 1; }
  (ulimit -c 0 && ulimit -v 4000000 && python3 -I "$ROOT/tests/lib/ressourcen_messen.py" $emu "$TMP/p") 2>&1
}

[ $# -gt 0 ] || set -- "$ROOT"/tests/ressourcen/*.lyx
for f in "$@"; do
  name="$(basename "$f" .lyx)"
  for z in ${RES_ZIELE:-x86}; do
    a="$(messen "$f" $z $N)" && [[ $a == rc=0* ]] || { echo "FAIL $name $z n=$N: $a"; FAIL=$((FAIL+1)); continue; }
    b="$(messen "$f" $z $((10*N)))" && [[ $b == rc=0* ]] || { echo "FAIL $name $z n=$((10*N)): $b"; FAIL=$((FAIL+1)); continue; }
    wachs=""
    # Unter qemu springt VmPeak um 64 MiB (Reserven des Emulators): dort nur VmHWM.
    for k in $([ $z = x86 ] && echo vmpeak) vmhwm fds; do
      x="${a#*$k=}"; x="${x%% *}"; y="${b#*$k=}"; y="${y%% *}"
      grenze=$TOL; [ $k = fds ] && grenze=0
      [ $((y-x)) -le $grenze ] || wachs+=" $k $x->$y"
    done
    grund="$([ -f "$BEKANNT" ] && awk -v n="$name" -v z="$z" '$1==n && $2==z { $1=""; $2=""; print substr($0,3) }' "$BEKANNT")"
    if [ -z "$wachs" ]; then
      if [ -n "$grund" ]; then echo "FAIL $name $z: waechst nicht mehr — Eintrag aus bekannt.txt streichen"; FAIL=$((FAIL+1))
      else echo "PASS $name $z"; OK=$((OK+1)); fi
    elif [ -n "$grund" ]; then echo "ROT  $name $z waechst:$wachs (bekannt: $grund)"; BEK=$((BEK+1))
    else echo "FAIL $name $z waechst mit der Wiederholung ($N -> $((10*N))):$wachs"; FAIL=$((FAIL+1)); fi
  done
done
[ $((OK+FAIL+BEK)) -gt 0 ] || FAIL=1
echo "--- $OK PASS, $BEK bekannt, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
