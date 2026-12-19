#!/usr/bin/env bash
# #3519: riscv64 legte Zeichenkettenliterale in das Code-Segment (r-x). Ein
# Schreibzugriff (StrSetChar, Ausgabepuffer) gab SIGSEGV, sys_read -14 --
# auf x86-64 und arm64 lief dasselbe Programm. Gemessen wird die Wirkung auf
# allen drei Zielen und am riscv-Erzeugnis, dass der Code unbeschreibbar bleibt.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
FAIL=0
cat > "$T/p.lyx" <<'LYX'
fn main(): int64 {
    var a: pchar := "abc";
    StrSetChar(a, 0, 88);
    PrintLn(a);
    var fd: int64 := sys_open("/dev/zero", 0, 0);
    var b: pchar := "....";
    var n: int64 := sys_read(fd, b, 4);
    PrintLn(n);
    var s: int64 := StrCharAt(b, 0) + StrCharAt(b, 3);
    PrintLn(s);
    PrintLn("ende");
    return 0;
}
LYX
printf 'Xbc\n4\n0\nende\n' > "$T/soll"
for z in x86_64 arm64 riscv; do
  emu=""; [ $z = arm64 ] && emu="$QEMU_ARM64"; [ $z = riscv ] && emu="$QEMU_RISCV64"
  [ $z = x86_64 ] || [ -n "$emu" ] || { echo "FAIL qemu fuer $z fehlt"; FAIL=1; continue; }
  "$LYXC" --target=$z "$T/p.lyx" -o "$T/$z" >"$T/$z.log" 2>&1 || { echo "FAIL $z uebersetzt nicht"; FAIL=1; continue; }
  (ulimit -c 0; $emu "$T/$z" >"$T/$z.out" 2>&1); rc=$?
  if [ $rc = 0 ] && cmp -s "$T/soll" "$T/$z.out"; then echo "PASS $z"
  else echo "FAIL $z rc=$rc: $(tr '\n' ' ' < "$T/$z.out")"; FAIL=1; fi
done
# Die andere Seite: kein Segment darf zugleich schreib- und ausfuehrbar sein.
if [ ! -f "$T/riscv" ] || readelf -lW "$T/riscv" | grep LOAD | grep -q 'WE\|W E'; then echo "FAIL riscv: kein Erzeugnis oder Segment W+X"; FAIL=1
else echo "PASS riscv: W^X"; fi
exit $FAIL
