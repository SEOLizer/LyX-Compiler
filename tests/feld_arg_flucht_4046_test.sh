#!/usr/bin/env bash
# tests/feld_arg_flucht_4046_test.sh -- #4046: festes Array-Feld an eine Funktion, die
# `@p[i]` nimmt oder `p` in einem Lambda erfasst. Verlaesst Zeiger/Lambda den Block
# nachweislich nicht, rechnet die Kopie; jedes Entweichen wird abgewiesen.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP"
FAIL=0
H='type H = struct { a: int64[4]; };'

pruef() {
  local z t run got
  for z in linux arm64 riscv64; do
    [ "$z" = arm64 ] && [ -z "$QEMU_ARM64" ] && { echo "HINWEIS: kein qemu-aarch64"; continue; }
    [ "$z" = riscv64 ] && [ -z "$QEMU_RISCV64" ] && { echo "HINWEIS: kein qemu-riscv64"; continue; }
    t=""; [ "$z" = linux ] || t="--target=$z"
    rm -f p.bin
    "$LYXC" "$1.lyx" -I . --std-path="$ROOT" $t -o p.bin >c.log 2>&1
    [ -f p.bin ] || { echo "FAIL $1 ($z) uebersetzt nicht: $(grep -m2 -i error c.log)"; FAIL=1; continue; }
    run=""; [ "$z" = arm64 ] && run="$QEMU_ARM64"; [ "$z" = riscv64 ] && run="$QEMU_RISCV64"
    got="$(timeout 60 $run ./p.bin 2>&1)"
    if [ "$got" = "$2" ]; then echo "PASS $1 ($z)"; else echo "FAIL $1 ($z): '$got' statt '$2'"; FAIL=1; fi
  done
}
nein() {   # $1 Name, $2 Deklarationen mit fn f(x: int64[4]), $3 weitere Argumente
  printf '%s\n%s\nfn main(): int64 { var h: H; var v: int64 := 0; var q: ^int64 := @v; f(h.a%s); return 0; }\n' "$H" "$2" "${3:-}" > "$1.lyx"
  if "$LYXC" "$1.lyx" --std-path="$ROOT" -o n.bin >c.log 2>&1; then echo "FAIL $1 angenommen"; FAIL=1
  elif grep -q 'Feld als Argument' c.log; then echo "PASS $1 abgewiesen"
  else echo "FAIL $1: $(grep -m1 -i error c.log)"; FAIL=1; fi
}

cat > lib.lyx <<'E'
unit lib;
fn setz(q: ^int64) { q^ := 7; }
pub fn lam(x: int64[4]): int64 { var g := fn (): int64 { x[1] := x[1] + 5; return x[0]; }; var r: int64 := g(); return r + g(); }
pub fn zg(x: int64[4]): int64 { var p: ^int64 := @x[2]; p^ := 4; p^ := p^ + 1; return p^ + x[2]; }
pub fn weiter(x: int64[4]): int64 { setz(@x[3]); return x[3]; }
E
HAUPT='fn main(): int64 { var h: H; h.a[0] := 3; PrintInt(lam(h.a)); PrintInt(h.a[1]); PrintInt(zg(h.a)); PrintInt(h.a[2]); PrintInt(weiter(h.a)); PrintInt(h.a[3]); return 0; }'
{ echo "$H"; sed -e 1d -e 's/^pub //' lib.lyx; echo "$HAUPT"; } > lokal.lyx
pruef lokal 61010577
printf 'import lib;\n%s\n%s\n' "$H" "$HAUPT" > importiert.lyx
pruef importiert 61010577

nein kopiert 'fn f(x: int64[4]) { var g := fn (): int64 { return x[0]; }; var k := g; }'
nein ausLambda 'fn f(x: int64[4]) { var g := fn (): int64 { return x[0]; }; var o := fn (): int64 { return g(); }; }'
nein zurueck 'fn f(x: int64[4]): ^int64 { var p: ^int64 := @x[0]; return p; }'
nein abgelegt 'var gp: ^int64 := null;
fn f(x: int64[4]) { var p: ^int64 := @x[0]; gp := p; }'
nein gemerkt 'var gp: ^int64 := null;
fn merk(q: ^int64) { gp := q; }
fn f(x: int64[4]) { merk(@x[0]); }'
nein imLambda 'fn f(x: int64[4]) { var p: ^int64 := @x[0]; var g := fn (): int64 { return p^; }; }'
nein fremd 'fn f(x: int64[4], q: ^int64) { var p: ^int64 := @x[0]; p^ := 1; q^ := 2; }' ', q'

exit $FAIL
