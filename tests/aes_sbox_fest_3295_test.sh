#!/bin/bash
# #3295: std.crypto.aescore fuellt die S-Box nicht mehr je Init per SubByte.
#
# Gemessen werden zwei Wirkungen:
#  (a) der WERT: AesSboxTabelle() (fest, FIPS 197) == SubByte(i) fuer alle 256
#      Eingaben, plus Stuetzwerte aus FIPS 197 (S(00)=63, S(53)=ED, S(FF)=16);
#  (b) die KOSTEN auf riscv64 unter qemu: die Zahl der ausgefuehrten
#      Uebersetzungsbloecke (qemu -d exec) fuer einen Aufruf von
#      AesCoreKeyExpand minus denselben Lauf ohne Aufruf. Vor dem Fix waren
#      es 66577 Bloecke (SubByte-Suche, 256 Mal); der feste Weg liegt weit
#      darunter. Die Schwelle ist grosszuegig gewaehlt; der gemessene Wert
#      steht im Bericht.
# Nicht gemessen: dass der Weg auf riscv64 erreicht wird — das zeigt (b) selbst.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
. "$(dirname "$0")/lib/qemu.sh"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

cat > "$T/tab.lyx" <<'EOF'
import std.io;
import std.crypto.aes;
import std.crypto.aes_xperm8;
fn main(): int64 {
  var t: int64 := AesSboxTabelle();
  var bad: int64 := 0;
  var i: int64 := 0;
  while (i < 256) {
    if (peek8(t + i) != SubByte(i)) { bad += 1; }
    i += 1;
  }
  PrintfI("abweichungen %d\n", bad);
  PrintfI("s00 %d\n", peek8(t + 0));
  PrintfI("s53 %d\n", peek8(t + 83));
  PrintfI("sff %d\n", peek8(t + 255));
  return 0;
}
EOF
ulimit -v 4000000
"$LYXC" --std-path="$REPO" "$T/tab.lyx" -o "$T/tab" > "$T/l.log" 2>&1 || { echo "FAIL tab uebersetzt nicht: $(grep -m1 -i error "$T/l.log")"; exit 1; }
got=$( ( ulimit -c 0; timeout 120 "$T/tab" ) )
[ "$got" = "$(printf 'abweichungen 0\ns00 99\ns53 237\nsff 22')" ] \
  && pr ok "AesSboxTabelle == SubByte fuer 256 Werte; FIPS-Stuetzwerte 63/ED/16" \
  || pr no "S-Box-Tabelle: $(echo $got | tr '\n' ' ')"

if [ -z "$QEMU_RISCV64" ]; then echo "SKIP: kein qemu-riscv64 (Kostenmessung)"; echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ] || exit 1; exit 77; fi

cat > "$T/base.lyx" <<'EOF'
import std.alloc;
import std.crypto.aescore;
fn main(): int64 {
  var k: pchar := alloc(32) as pchar;
  var rk: pchar := alloc(256) as pchar;
  var r: int64 := 10;
  return 0;
}
EOF
sed -e 's/var r: int64 := 10;/var r: int64 := AesCoreKeyExpand(k as int64, 16, rk as int64);/' "$T/base.lyx" > "$T/probe.lyx"
for n in base probe; do
  "$LYXC" --std-path="$REPO" --target=riscv64 "$T/$n.lyx" -o "$T/$n.rv" > "$T/l.log" 2>&1 || { echo "FAIL $n uebersetzt nicht fuer riscv64"; exit 1; }
  ( ulimit -c 0; timeout 120 "$QEMU_RISCV64" -d exec -D "$T/$n.ex" "$T/$n.rv" >/dev/null 2>&1 )
done
nb=$(grep -c '^Trace' "$T/base.ex"); np=$(grep -c '^Trace' "$T/probe.ex")
d=$((np - nb))
[ "$d" -lt 2000 ] && [ "$d" -ge 0 ] && pr ok "riscv64: AesCoreKeyExpand kostet $d Bloecke je Init (base $nb, probe $np; Schwelle 2000)" \
  || pr no "riscv64: AesCoreKeyExpand kostet $d Bloecke je Init (base $nb, probe $np)"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: AES-S-Box fest (#3295)"
