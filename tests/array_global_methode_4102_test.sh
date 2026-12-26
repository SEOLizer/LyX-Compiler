#!/usr/bin/env bash
# tests/array_global_methode_4102_test.sh — #4102: x86 meldete fuer `z.push(4)` auf
# einer Modulvariable `T[]` "undefined function 'push'", `z.len` liess sich nicht
# uebersetzen bzw. las vor dem ersten push [0+8]. Gemessen werden die WERTE.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
no() { echo "FAIL $1"; FAIL=1; }

cat > "$TMP/u.lyx" <<'EOF'
unit u;
pub var zu: int64[];
EOF
cat > "$TMP/m.lyx" <<'EOF'
import u;
import std.io;
var z: int64[];
var leer: int64[];
var f: array<int64>;
var s: array<pchar>;
var d: array<f64>;
type H = class { n: int64; fn push(x: int64) { self.n := x; } };
var h: H;
fn lokal(): int64 { var z: int64[]; z.push(100); return len(z); }
fn main(): int64 {
  PrintLn(leer.len + leer.length);
  z.push(4); z.append(5); z!.push(6); f.push(1); zu.push(9); s.push("ab"c); d.push(2.5);
  h := new H(); h.push(31);
  PrintLn(z.pop()); PrintLn(z.len); PrintLn(z[0] * 10 + z[1]); PrintLn(f[0] + zu.pop());
  PrintLn(s.pop()); PrintLn(d.pop()); PrintLn(h.n); PrintLn(lokal()); PrintLn(z.length);
  return 0;
}
EOF
erw="0 6 2 45 10 ab 2.500000 31 1 2 "
for z in x86_64 arm64 riscv64; do
  fl=""; [ $z = x86_64 ] || fl="--target=$z"
  if ! (ulimit -v 8000000; timeout 90 "$LYXC" $fl --std-path="$ROOT" -I "$TMP" "$TMP/m.lyx" -o "$TMP/m.$z") >"$TMP/log" 2>&1; then
    no "$z: $(grep -i error "$TMP/log" | head -2)"; continue; fi
  case $z in
    x86_64) aus="$("$TMP/m.$z" | tr '\n' ' ')" ;;
    arm64) [ -z "$QEMU_ARM64" ] && { echo "SKIP $z"; continue; }; aus="$("$QEMU_ARM64" "$TMP/m.$z" | tr '\n' ' ')" ;;
    riscv64) [ -z "$QEMU_RISCV64" ] && { echo "SKIP $z"; continue; }; aus="$("$QEMU_RISCV64" "$TMP/m.$z" | tr '\n' ' ')" ;;
  esac
  [ "$aus" = "$erw" ] && echo "PASS $z" || no "$z: '$aus' statt '$erw'"
done
printf 'var z: int64[3];\nfn main(): int64 { z.push(4); return 0; }\n' > "$TMP/fest.lyx"
if timeout 90 "$LYXC" --std-path="$ROOT" "$TMP/fest.lyx" -o "$TMP/fest" >"$TMP/log" 2>&1; then no "festes Array: angenommen"
else grep -q "fester Groesse" "$TMP/log" && echo "PASS festes Array abgewiesen" || no "festes Array: $(head -3 "$TMP/log")"; fi
exit $FAIL
