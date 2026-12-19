#!/usr/bin/env bash
# #3517: profile_enter/leave/report auf den IR-Zielen (arm64, riscv). Vorher:
# "IR-Opcode 161 unbekannt". Gemessen wird der Bericht auf stderr: Aufrufzahl,
# Mittel = Summe/Aufrufe, und dass die lange Strecke wirklich Zeit traegt.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $*"; PASS=$((PASS+1)); }
rot() { echo "FAIL $*"; FAIL=$((FAIL+1)); }
[ -n "$QEMU_ARM64" ] && [ -n "$QEMU_RISCV64" ] || { echo "FAIL qemu: arm64 und riscv64 werden gebraucht"; exit 1; }

cat > "$TMP/p.lyx" <<'LYX'
fn arbeit(n: int64): int64 { var s: int64 := 0; var i: int64 := 0; while i < n { s := s + i; i := i + 1; } return s; }
fn main(): int64 {
  var i: int64 := 0;
  while i < 3 { profile_enter("kurz"c); profile_leave("kurz"c); i := i + 1; }
  profile_enter("lang"c);
  PrintLn(arbeit(3000000));
  profile_leave("lang"c);
  profile_enter("offen"c);
  profile_report();
  return 0;
}
LYX

for ziel in arm64 riscv; do
  emu="$QEMU_ARM64"; [ $ziel = riscv ] && emu="$QEMU_RISCV64"
  for o in -O0 -O2; do
    if ! "$LYXC" --std-path="$ROOT" --target=$ziel $o "$TMP/p.lyx" -o "$TMP/p" >"$TMP/bau.log" 2>&1; then
      rot "$ziel $o: uebersetzt nicht: $(grep -m1 -i error "$TMP/bau.log")"; continue
    fi
    (ulimit -v 4000000; timeout 60 $emu "$TMP/p" >"$TMP/out" 2>"$TMP/err"); rc=$?
    [ $rc = 0 ] && [ "$(cat "$TMP/out")" = 4499998500000 ] || rot "$ziel $o: rc=$rc out=$(cat "$TMP/out")"
    u="$(awk '$1=="[PROFILE]" { n=$2; c[n]=$3; t[n]=$5; a=$8; if (a != int(t[n]/c[n])) x="mittel " n; z++ }
         END { if (x!="") print x; else if (z!=2 || c["kurz:"]!=3 || c["lang:"]!=1) print "zahlen " z " " c["kurz:"] " " c["lang:"];
               else if (t["lang:"] < 1000000 || t["kurz:"] >= t["lang:"]) print "zeit " t["kurz:"] " " t["lang:"]; else print "ok" }' "$TMP/err")"
    [ "$u" = ok ] && ok "$ziel $o: Bericht" || rot "$ziel $o: $u: $(cat "$TMP/err")"
  done
done
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
