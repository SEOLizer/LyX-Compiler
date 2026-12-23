#!/usr/bin/env bash
# tests/enum_frei_3840_test.sh — #3840: Bloecke eines nicht entkommenden Nutzlast-Enum-
# Werts gehen am Blockende und bei Neuzuweisung zurueck. Gemessen: Ausgabe (auch
# entkommende Werte) und Spitzenspeicher (ohne Freigabe weit ueber 100 MB).
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/m.lyx" <<'EOT'
enum E { Ok(int64), Drei(int64, int64), Nix }
var halt: E;
fn nimm(x: E) { halt := x; }
fn gib(i: int64): E { var e: E := Ok(i); return e; }
fn arm(i: int64): int64 {
  var e: E := Ok(i);
  match e { case Ok(v) => { return v; } case _ => {} }
  return 0;
}
fn main(): int64 {
  var i: int64 := 0; var s: int64 := 0;
  while (i < 3000000) {
    var e: E := Ok(i);
    var d: E := Drei(i, i);
    match e { case Ok(v) => { s := s + v; } case _ => {} }
    e := Ok(2);
    if (e == Nix) { s := 0; }
    e := Drei(1, 2);
    match e { case Drei(a, b) => { s := s + b; } case _ => {} }
    s := s + arm(1);
    i := i + 1;
    if (i % 2 == 0) { continue; }
  }
  PrintInt(s); PrintLn(""c);
  // Flucht: Alias, Return, Argument, Array
  var a: array<E>;
  var k: int64 := 0;
  while (k < 3) { var f: E := Ok(10 + k); var g: E := f; push(a, g); var h: E := Ok(20 + k); push(a, h); k := k + 1; }
  var r: E := gib(31); var w: E := Ok(32); nimm(w);
  var j: int64 := 0; while (j < 1000) { var z: E := Ok(999); match z { case Ok(v) => {} case _ => {} } j := j + 1; }
  var n: int64 := 0;
  while (n < 6) { var x: E := a[n]; match x { case Ok(v) => { PrintInt(v); PrintStr(" "c); } case _ => { PrintStr("? "c); } } n := n + 1; }
  match r { case Ok(v) => { PrintInt(v); } case _ => { PrintStr("?"c); } }
  match halt { case Ok(v) => { PrintInt(v); } case _ => { PrintStr("?"c); } }
  var q: int64 := 0;
  while (q < 2000000) { var y: E := Ok(q); match y { case Ok(v) => {} case _ => {} } if (q > 1999998) { break; } q := q + 1; }
  PrintLn(""c);
  return 0;
}
EOT
SOLL="4500007500000
10 20 11 21 12 22 3132"
[ -x /usr/bin/time ] || { echo "SKIP: /usr/bin/time fehlt"; exit 77; }

for z in linux linux:-O2 arm64:${QEMU_ARM64:-qemu-fehlt} riscv64:${QEMU_RISCV64:-qemu-fehlt}; do
  t=${z%%:*}; q=${z#*:}; opt=""; [ "$q" = "-O2" ] && { opt=-O2; q=""; }; [ "$q" = linux ] && q=""
  if [ "$q" = qemu-fehlt ]; then echo "SKIP $t: qemu fehlt"; continue; fi
  if ! "$LYXC" "$TMP/m.lyx" --std-path="$ROOT" --target="$t" $opt -o "$TMP/m.bin" > "$TMP/c.log" 2>&1; then
    bad "$t $opt: uebersetzt nicht: $(grep -im1 error "$TMP/c.log")"; continue; fi
  got=$(ulimit -v 4000000; /usr/bin/time -o "$TMP/kb" -f '%M' timeout 60 $q "$TMP/m.bin")
  kb=$(tail -1 "$TMP/kb")
  if [ "$got" = "$SOLL" ]; then ok "$t $opt Werte"; else bad "$t $opt: '$got'"; fi
  if [ "$kb" -lt 60000 ]; then ok "$t $opt Speicher ${kb} kB"; else bad "$t $opt: ${kb} kB, Bloecke nicht zurueckgegeben"; fi
done
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
