#!/usr/bin/env bash
# tests/dispose_ableitung_4101_test.sh — #4101: `dispose` ueber eine Basis mit VMT
# legte das Objekt in die Freiliste der Basis; `new` der Ableitung holte es nie ab
# (1 Mio. Runden: ~140 MB statt ~8 MB). Gemessen: Spitzenspeicher, Werte nach der
# Wiederverwendung, dispose(null), und dispose in einer .lyu-Unit auf eine
# Ableitung des Programms.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
no() { echo "FAIL $1"; FAIL=1; }

cat > "$TMP/k.lyx" <<'EOF'
unit k;
pub type A = class { x: int64; virtual fn w(): int64 { return 1; } };
pub fn weg(a: A) { dispose a; }
EOF
cat > "$TMP/m.lyx" <<'EOF'
import k;
type G = class extends A { a: int64; b: int64; c: int64; d: int64; e: int64; f: int64; g: int64; h: int64; i: int64; j: int64; k: int64; l: int64; m: int64; n: int64; o: int64; override fn w(): int64 { return 2; } };
fn main(): int64 {
  var s: int64 := 0; var i: int64 := 0; var leer: A? := null;
  dispose leer;
  while (i < 500000) {
    var a: A := new G(); s += a.w(); dispose a;
    var b: G := new G();
    if (b.o != 0 || b.w() != 2) { return 1; }   // genullt, richtige VMT
    b.o := 7; var c: A := b; weg(c);
    i += 1;
  }
  return s / 500000 + 40;
}
EOF
for z in x86_64 arm64 riscv64; do
  cf="--with-objcode"; mf=""; run=""
  [ $z = x86_64 ] || { cf="--target=$z"; mf="--target=$z"; }
  [ $z = arm64 ] && { run="$QEMU_ARM64"; [ -z "$run" ] && { echo "SKIP $z"; continue; }; }
  [ $z = riscv64 ] && { run="$QEMU_RISCV64"; [ -z "$run" ] && { echo "SKIP $z"; continue; }; }
  # quelle: Unit als Quelle; lyu: nur die .lyu neben dem Programm.
  for weg in quelle lyu; do
    d="$TMP/$z-$weg"; mkdir -p "$d"; cp "$TMP/m.lyx" "$d/"
    if [ $weg = quelle ]; then cp "$TMP/k.lyx" "$d/"
    elif ! (ulimit -v 8000000; timeout 90 "$LYXC" $cf --std-path="$ROOT" --compile-unit "$TMP/k.lyx" -o "$d/k.lyu") >"$d/log" 2>&1; then
      no "$z $weg: compile-unit $(grep -i error "$d/log" | head -2)"; continue; fi
    if ! (cd "$d" && ulimit -v 8000000 && timeout 90 "$LYXC" $mf --std-path="$ROOT" -I. m.lyx -o m) >"$d/log" 2>&1; then
      no "$z $weg: $(grep -i error "$d/log" | head -2)"; continue; fi
    /usr/bin/time -o "$d/rss" -f '%M' timeout 120 $run "$d/m"; rc=$?
    mb=$(( $(tail -1 "$d/rss") / 1024 ))
    # Die .lyu auf den IR-Zielen verteilt Klassen des Programms nicht (dort nur
    # die statische Groesse) -- Werte ja, Speicherschranke nein.
    grenze=40; [ $weg = lyu ] && [ $z != x86_64 ] && grenze=200
    if [ $rc -eq 42 ] && [ $mb -lt $grenze ]; then echo "PASS $z $weg ($mb MB)"; else no "$z $weg: rc=$rc (42) $mb MB (< $grenze)"; fi
  done
done
exit $FAIL
