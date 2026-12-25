#!/usr/bin/env bash
# tests/nutzerfn_arraynamen_4059_test.sh -- #4059: eine eigene Funktion
# push/append/pop verdeckt die Array-Operation (x86-64 wie arm64/riscv64). Beide Seiten:
# die Methodenform und Funktionen importierter Units (ebnf.md 15.4) bleiben die Operation.
set -uo pipefail
ulimit -c 0
ulimit -s 8192
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cd "$TMP" || exit 1
FAIL=0

# pruef <name> <erwartete Ausgabe> -- Quelle in $TMP/<name>.lyx
pruef() {
  local z t run got mb
  for z in linux arm64 riscv64; do
    [ "$z" = arm64 ] && [ -z "$QEMU_ARM64" ] && { echo "HINWEIS: kein qemu-aarch64"; continue; }
    [ "$z" = riscv64 ] && [ -z "$QEMU_RISCV64" ] && { echo "HINWEIS: kein qemu-riscv64"; continue; }
    t=""; [ "$z" = linux ] || t="--target=$z"
    rm -f "$TMP/p.bin"
    "$LYXC" "$TMP/$1.lyx" --std-path="$ROOT" $t -o "$TMP/p.bin" >"$TMP/c.log" 2>&1
    [ -f "$TMP/p.bin" ] || { echo "FAIL $1 ($z) uebersetzt nicht: $(grep -m2 -i 'error\|lyxc:' "$TMP/c.log")"; FAIL=1; continue; }
    run=""; [ "$z" = arm64 ] && run="$QEMU_ARM64"; [ "$z" = riscv64 ] && run="$QEMU_RISCV64"
    got="$(/usr/bin/time -o "$TMP/rss" -f '%M' timeout 60 $run "$TMP/p.bin" 2>&1)"
    mb=$(( $(tail -1 "$TMP/rss") / 1024 ))
    if [ "$got" != "$2" ]; then echo "FAIL $1 ($z): '$got' statt '$2'"; FAIL=1
    elif [ "$mb" -gt 500 ]; then echo "FAIL $1 ($z): $mb MB"; FAIL=1
    else echo "PASS $1 ($z)"; fi
  done
}
# nein <name> <Teil der Meldung>
nein() {
  if "$LYXC" "$TMP/$1.lyx" --std-path="$ROOT" -o "$TMP/n.bin" >"$TMP/c.log" 2>&1; then echo "FAIL $1 angenommen"; FAIL=1
  elif grep -q "$2" "$TMP/c.log"; then echo "PASS $1 abgewiesen"
  else echo "FAIL $1: $(grep -m1 error "$TMP/c.log")"; FAIL=1; fi
}

cat > "$TMP/eigen.lyx" <<'EOF'
import src.std.io;
fn pop(a: int64[]): int64 { return 100; }
fn push(a: int64[], v: int64): int64 { return 200 + v; }
fn append(a: int64[], v: int64): int64 { return 300 + v; }
fn main(): int64 {
  var a: int64[] := [7, 8];
  PrintLn(pop(a)); PrintLn(push(a, 1)); PrintLn(append(a, 2)); PrintLn(len(a));
  a.push(5); PrintLn(len(a)); PrintLn(a.pop()); PrintLn(len(a));
  var s: pchar[] := ["x", "y"]; PrintLn(s.pop()); return 0;
}
EOF
pruef eigen $'100\n201\n302\n2\n3\n5\n2\ny'
cat > "$TMP/lpub.lyx" <<'EOF'
unit lpub;
pub fn pop(a: pchar[]): int64 { return 55; }
pub fn push(a: int64[], v: int64) { PrintLn(77); }
pub fn append(a: int64[], v: int64) { PrintLn(78); }
EOF
cat > "$TMP/imp.lyx" <<'EOF'
import src.std.io;
import lpub;
fn main(): int64 {
  var s: pchar[] := ["x", "y"]; PrintLn(pop(s));
  var a: int64[] := [1, 2]; push(a, 5); append(a, 6); PrintLn(len(a)); return 0;
}
EOF
pruef imp $'y\n4'
cat > "$TMP/lpriv.lyx" <<'EOF'
unit lpriv;
fn pop(a: int64[]): int64 { return 55; }
pub fn f(): int64 { return 1; }
EOF
cat > "$TMP/priv.lyx" <<'EOF'
import src.std.io;
import lpriv;
fn main(): int64 { var a: int64[] := [1, 2]; PrintLn(pop(a)); PrintLn(len(a)); return 0; }
EOF
pruef priv $'2\n1'
exit $FAIL
