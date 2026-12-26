#!/usr/bin/env bash
# tests/arm64_grosse_seiten_4115_test.sh -- #4115: arm64-Kerne mit 16K- oder 64K-Seiten.
# qemu-user hat keinen Schalter fuer die Seitengroesse, gemessen wird darum am Erzeugnis
# (statisch und mit extern fn): keine zwei PT_LOAD mit verschiedenen Rechten teilen sich eine
# 64-KiB-Seite, offset % 64K == vaddr % 64K, und mprotect einer ro-Region bekommt eine auf
# 64 KiB ausgerichtete Adresse (qemu -strace). Ein echter 64K-Kernel laeuft hier nicht.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
RE="$(command -v aarch64-linux-gnu-readelf || command -v readelf || true)"
[ -n "$RE" ] || { echo "SKIP kein readelf"; exit 77; }
printf 'region ROM size=100 ro\nregion ROM2 size=70000 ro\nregion RAM size=100\n' > "$TMP/p.txt"

# seiten BIN: LOAD-Segmente auf 64-KiB-Seiten pruefen; Ausgabe = Verstoss oder leer
seiten() {
  "$RE" -lW "$1" | awk '$1=="LOAD"{
      off=strtonum($2); va=strtonum($3); sz=strtonum($6); f=""; for(i=7;i<NF;i++) f=f $i
      if ((va-off)%65536) print "offset/vaddr " $2 " " $3
      a=int(va/65536); b=int((va+sz-1)/65536)
      for(p=a;p<=b;p++){ if ((p in r) && r[p]!=f) print "Seite " p " doppelt (" r[p] "/" f ")"; r[p]=f }
  }'
}

cat > "$TMP/ro.lyx" <<'LYX'
import src.std.io;
var vor: int64 := 7;
var a: int64 region ROM := 5;
var b: int64 region ROM2 := 6;
var r: int64 region RAM := 1;
fn main(): int64 { r := 2; vor := 8; PrintLn(a + b + vor + r); return 0; }
LYX
cat > "$TMP/ex.lyx" <<'LYX'
import src.std.io;
@cap(system.ffi)
extern fn getpid(): int32 link "libc.so.6";
var vor: int64 := 7;
var a: int64 region ROM := 5;
var b: int64 region ROM2 := 6;
var r: int64 region RAM := 1;
fn main(): int64 { r := 2; vor := 8; PrintLn(a + b + vor + r + ((getpid() > 0) as int64) - 1); return 0; }
LYX
printf 'import src.std.io;\nvar g: int64 := 20;\nfn main(): int64 { g := g + 1; PrintLn(g); return 0; }\n' > "$TMP/glob.lyx"

export QEMU_LD_PREFIX="${QEMU_LD_PREFIX:-/usr/aarch64-linux-gnu}"
for f in ro:21 ex:21 glob:21; do
  n="${f%:*}"; soll="${f#*:}"
  if ! "$LYXC" --std-path="$ROOT" --target=arm64 --speicherprofil="$TMP/p.txt" "$TMP/$n.lyx" -o "$TMP/$n" >"$TMP/cc" 2>&1; then
    no "$n" "$(grep -i error "$TMP/cc" | head -2)"; continue; fi
  v="$(seiten "$TMP/$n")"
  [ -z "$v" ] && ok "$n seiten" || no "$n seiten" "$v"
  if [ -z "$QEMU_ARM64" ] || { [ $n = ex ] && [ ! -e "$QEMU_LD_PREFIX/lib/ld-linux-aarch64.so.1" ]; }; then
    echo "SKIP $n laeuft nicht (qemu/Lader fehlt)"; continue; fi
  got="$(timeout 30 $QEMU_ARM64 -strace "$TMP/$n" 2>"$TMP/st")"; rc=$?
  [ "$got" = "$soll" ] && [ $rc = 0 ] && ok "$n laeuft" || no "$n laeuft" "rc=$rc got='$got'"
  [ $n = glob ] && continue
  # nur das eigene Abbild (unter 16 MiB) -- der Lader ruft mprotect selbst
  adr="$(grep -ao 'mprotect(0x0000000000[0-9a-f]*,[0-9]*,PROT_READ)' "$TMP/st" | sed 's/mprotect(//; s/,.*//')"
  anz=0; schief=""
  for x in $adr; do anz=$((anz+1)); [ $((x % 65536)) = 0 ] || schief="$x"; done
  [ $anz = 2 ] && [ -z "$schief" ] && ok "$n mprotect" || no "$n mprotect" "anz=$anz schief=$schief"
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
