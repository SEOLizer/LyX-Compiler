#!/usr/bin/env bash
# tests/tupel_literal_4064_test.sh -- #4064: Tupelwerte und Array-Literal-Elemente
# werden geprueft und umgeschrieben (Nutzlast-Enum-Erzeugung). Gemessen wird der WERT.
set -uo pipefail
ulimit -c 0
ulimit -s 8192
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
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

cat > "$TMP/tu.lyx" <<'E'
enum E { N, Z(int64) }
var g: [2]E := [Z(7), N];
fn wert(e: E): int64 { match e { case Z(v) => { return v; } case N => { return 0; } } return -1; }
fn roh(x: int64): int64 { if peek64(x) == 0 { return 0; } return peek64(x + 8); }
fn two(): (E, E) { return (Z(1), Z(2)); }
fn halb(): (E, E) { return (N, Z(3)); }
fn main(): int64 {
  var a, b := two(); PrintInt(roh(a as int64)); PrintInt(roh(b as int64));
  var c, d := halb(); PrintInt(roh(c as int64)); PrintInt(roh(d as int64));
  var p, q := (Z(4), Z(5)); PrintInt(roh(p as int64)); PrintInt(roh(q as int64));
  var l: [2]E := [Z(6), N]; var l0: E := l[0]; var l1: E := l[1]; PrintInt(wert(l0)); PrintInt(wert(l1));
  var g0: E := g[0]; var g1: E := g[1]; PrintInt(wert(g0)); PrintInt(wert(g1));
  PrintStr("\n"); return 0;
}
E
pruef tu "1203456070"
cat > "$TMP/gen.lyx" <<'E'
import std.enumeq;
enum O<T> { Nix, Ja(T) }
fn two(): (O<int64>, O<int64>) { return (Ja(1), Nix); }
fn main(): int64 { var a, b := two(); PrintInt((a == Ja(1)) as int64); PrintInt((b == Nix) as int64); PrintInt((a == Nix) as int64); PrintStr("\n"); return 0; }
E
pruef gen "110"
printf 'enum E { N, Z(int64) }\nfn two(): (E, E) { return (Z(1), 5); }\nfn main(): int64 { return 0; }\n' > "$TMP/falsch.lyx"
printf 'enum E { N, Z(int64) }\nfn main(): int64 { var a: [1]E := [Z("x")]; return 0; }\n' > "$TMP/argtyp.lyx"
printf 'fn main(): int64 { var s: pchar := "a"; var a: [1]int64 := [s * 2]; return 0; }\n' > "$TMP/imlit.lyx"
printf 'enum E { N, Z(int64) }\nvar g: [2]E := [Z(1), 5];\nfn main(): int64 { return 0; }\n' > "$TMP/modul.lyx"
printf 'enum E { N, Z(int64) }\nfn main(): int64 { var g: [2]E := [Z(1), 5]; return 0; }\n' > "$TMP/lokal.lyx"
printf 'enum E { N, Z(int64) }\nfn main(): int64 { var g: [2]E := [N, N]; g := [Z(1), "x"]; return 0; }\n' > "$TMP/zuw.lyx"
nein falsch "Element ist kein Wert"
nein modul "Element ist kein Wert"
nein lokal "Element ist kein Wert"
nein zuw "Element ist kein Wert"
nein argtyp "Argumenttyp passt nicht"
nein imlit "Operator"
exit $FAIL
