#!/bin/bash
# #2891 std.fixed, #2888 std.f128, #2905 std.ndarray auf x86-64 UND (qemu) auf
# arm64/riscv64, dem gemeinsamen IR-Weg.
#
# f128: tests/f128_2888/treiber.lyx rechnet eingabe.txt nach, soll.txt stammt
# aus gcc/libquadmath (tests/f128_2888/gen.c, `./gen 120 1`, dazu am Ende
# Dezimaltexte auf und neben Rundungsmitten, exakt mit Python gerundet).
# Verglichen wird das Bitmuster.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }

REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

lauf() { # ziel, emulator
  local ziel=$1 emu=$2 flag="" t
  [ "$ziel" = x86_64 ] || flag="--target=$ziel"
  for t in fixed_test f128_test ndarray_test f128_2888/treiber; do
    local n=${t##*/}
    if ! "$LYXC" --std-path="$REPO" $flag "tests/$t.lyx" -o "$T/$n-$ziel" > "$T/bau.log" 2>&1; then
      pr no "$ziel $n uebersetzt nicht"; tail -5 "$T/bau.log"; continue
    fi
    if [ "$n" = treiber ]; then
      (ulimit -v 4000000; timeout 300 $emu "$T/$n-$ziel" < tests/f128_2888/eingabe.txt > "$T/ist" 2>/dev/null)
      if cmp -s "$T/ist" tests/f128_2888/soll.txt; then pr ok "$ziel f128-Vektoren bitgleich"
      else pr no "$ziel f128-Vektoren"; diff "$T/ist" tests/f128_2888/soll.txt | head -5; fi
    else
      (ulimit -v 4000000; timeout 300 $emu "$T/$n-$ziel" > "$T/aus" 2>&1)
      local rc=$?
      if [ $rc = 0 ] && grep -q 'ALL PASS' "$T/aus"; then pr ok "$ziel $n"
      else pr no "$ziel $n rc=$rc"; grep FAIL "$T/aus" | head -5; fi
    fi
  done
}

lauf x86_64 ""
if [ -n "$QEMU_ARM64" ]; then lauf arm64 "$QEMU_ARM64 -L /usr/aarch64-linux-gnu"; else echo "SKIP qemu-aarch64 fehlt"; fi
if [ -n "$QEMU_RISCV64" ]; then lauf riscv64 "$QEMU_RISCV64 -L /usr/riscv64-linux-gnu"; else echo "SKIP qemu-riscv64 fehlt"; fi

# Die lauten Abbrueche: je ein Aufruf, der NICHT zurueckkommen darf.
for fall in "FixMulQ(1, 1, 63)" "FixDivQ(1, 0, 15)" "FixSqrtQ(0 - 1, 15)"; do
  printf 'unit main;\nimport std.fixed;\nfn main(): int64 { var r: int64 := %s; PrintInt(r); return 0; }\n' "$fall" > "$T/p.lyx"
  "$LYXC" --std-path="$REPO" "$T/p.lyx" -o "$T/p" > "$T/bau.log" 2>&1 || { pr no "$fall uebersetzt nicht"; continue; }
  (ulimit -c 0; "$T/p" > "$T/aus" 2>&1); rc=$?
  if [ $rc != 0 ] && grep -q 'std.fixed' "$T/aus"; then pr ok "$fall bricht ab"; else pr no "$fall rc=$rc"; fi
done

echo "--- $PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
