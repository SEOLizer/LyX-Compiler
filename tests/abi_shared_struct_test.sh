#!/usr/bin/env bash
# tests/abi_shared_struct_test.sh — #3555: `--shared` fuer arm64 und riscv64
# nimmt einen @export mit Struct nach Wert NICHT an. Gemessen wird die WIRKUNG:
# rc != 0, die Meldung nennt den Namen der Funktion, und es entsteht keine
# .so. Gegenprobe: derselbe Export mit reinen Skalaren baut weiter eine .so,
# und ein Struct in einer NICHT exportierten Funktion bleibt unberuehrt.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
export LYXC
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cat > "$T/struct.lyx" <<'EOS'
type S16 = struct { f0: int64; f1: int64; };
@export
fn e_par(a: int64, s: S16): int64 { return a + s.f0; }
fn main(): int64 { return 0; }
EOS
cat > "$T/ret.lyx" <<'EOS'
type S16 = struct { f0: int64; f1: int64; };
@export
fn e_ret(a: int64): S16 { var r: S16; r.f0 := a; r.f1 := a; return r; }
fn main(): int64 { return 0; }
EOS
cat > "$T/skalar.lyx" <<'EOS'
type S16 = struct { f0: int64; f1: int64; };
@export
fn e_ok(a: int64, b: int64): int64 { return a + b; }
fn helfer(s: S16): int64 { return s.f0; }
fn main(): int64 { var s: S16; s.f0 := 1; s.f1 := 2; return helfer(s); }
EOS

for z in arm64 riscv64; do
  for f in struct ret; do
    rm -f "$T/liblyx.so"
    (cd "$T" && "$LYXC" --target=$z --shared "$f.lyx" --std-path="$ROOT" -o liblyx.so) >"$T/$z-$f.log" 2>&1; rc=$?
    name="e_par"; [ $f = ret ] && name="e_ret"
    if [ $rc != 0 ] && [ ! -e "$T/liblyx.so" ] && grep -q "$name" "$T/$z-$f.log" && grep -q "(#3555)" "$T/$z-$f.log"; then
      ok "$z $f: laut abgewiesen, keine .so"
    else nok "$z $f: rc=$rc so=$([ -e "$T/liblyx.so" ] && echo ja || echo nein) $(grep -m1 error "$T/$z-$f.log")"; fi
  done
  rm -f "$T/liblyx.so"
  (cd "$T" && "$LYXC" --target=$z --shared skalar.lyx --std-path="$ROOT" -o liblyx.so) >"$T/$z-ok.log" 2>&1; rc=$?
  if [ $rc = 0 ] && [ -s "$T/liblyx.so" ]; then ok "$z Skalar-Export: .so entsteht weiter"
  else nok "$z Skalar-Export: rc=$rc $(grep -m1 error "$T/$z-ok.log")"; fi
done

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
