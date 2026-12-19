#!/usr/bin/env bash
# tools/zustandstest.sh — zustandsbasierte Tests (#3507): tests/zustand/zustand.lyx
# je Startwert uebersetzen, ausfuehren, von modell.py beurteilen lassen. Alle
# Ziele muessen ausserdem dieselbe Spur liefern.
#
#   ZUSTAND_SAATEN="1 2 3"  ZUSTAND_SCHRITTE=720  ZUSTAND_ZIELE="x86 arm64 riscv"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/qemu.sh"
SCHRITTE="${ZUSTAND_SCHRITTE:-720}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0; N=0

for saat in ${ZUSTAND_SAATEN:-1 2 3 4 5}; do
  sed "s/@SAAT@/$saat/; s/@SCHRITTE@/$SCHRITTE/" "$ROOT/tests/zustand/zustand.lyx" > "$TMP/z.lyx"
  erste=""
  for z in ${ZUSTAND_ZIELE:-x86 arm64 riscv}; do
    tflag=""; emu=""
    case $z in
      arm64) tflag=--target=arm64; emu="$QEMU_ARM64" ;;
      riscv) tflag=--target=riscv; emu="$QEMU_RISCV64" ;;
    esac
    [ $z = x86 ] || [ -n "$emu" ] || { echo "FAIL qemu fuer $z fehlt"; FAIL=1; continue; }
    N=$((N+1))
    if ! (cd "$ROOT" && ulimit -v 8000000 && "$LYXC" --std-path="$ROOT" $tflag "$TMP/z.lyx" -o "$TMP/$z") >"$TMP/log" 2>&1; then
      echo "FAIL saat=$saat $z: uebersetzt nicht: $(grep -m1 -i error "$TMP/log")"; FAIL=1; continue
    fi
    (ulimit -c 0 && ulimit -v 4000000 && ulimit -f 200000 && exec timeout 120 $emu "$TMP/$z") >"$TMP/$z.spur" 2>/dev/null
    rc=$?
    if ! urteil="$(python3 -I "$ROOT/tests/zustand/modell.py" "$TMP/$z.spur" "$SCHRITTE" "$saat" 2>&1)" || [ $rc != 0 ]; then
      echo "FAIL saat=$saat $z (rc=$rc): $urteil"; FAIL=1
    elif [ -n "$erste" ] && ! cmp -s "$erste" "$TMP/$z.spur"; then
      echo "FAIL saat=$saat $z: Spur weicht vom ersten Ziel ab"; FAIL=1
    else echo "PASS saat=$saat $z"; fi
    [ -n "$erste" ] || erste="$TMP/$z.spur"
  done
done
[ $N -gt 0 ] || FAIL=1
echo "--- $N Laeufe, $SCHRITTE Schritte je Lauf, $([ $FAIL = 0 ] && echo gruen || echo ROT)"
exit $FAIL
