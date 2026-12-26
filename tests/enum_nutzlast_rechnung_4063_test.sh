#!/usr/bin/env bash
# tests/enum_nutzlast_rechnung_4063_test.sh -- #4063: keine Rechnung mit Nutzlast-Enum-Werten (Adresse).
# Beide Seiten: die Rechnungen werden abgewiesen, Vergleiche/Cast rechnen weiter richtig.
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

kopfz='enum E { A, T(int64) }'
ab() {  # ab <name> <Rumpf>
  printf '%s\nfn main(): int64 { var e: E := A; var x: int64 := 0; %s PrintInt(x); return 0; }\n' "$kopfz" "$2" > "$TMP/$1.lyx"
  nein "$1" "#4063"
}
ab plus 'x := e + 1;'
ab rechts 'x := 1 - e;'
ab variante 'x := 1 + T(5);'
ab leer 'x := A * 2;'
ab schieben 'x := e << 1;'
ab bits 'x := e & 1;'
ab und 'if (e && true) { x := 1; }'
ab minus 'x := -e;'
ab nicht 'x := ~e;'
ab verbund 'x += e;'
printf '%s\nvar g: E := A;\nvar x: int64 := g + 1;\nfn main(): int64 { return x; }\n' "$kopfz" > "$TMP/global.lyx"
nein global "#4063"
cat > "$TMP/ok.lyx" <<'E'
enum E { A, T(int64) }
enum F { P, Q }
fn main(): int64 {
  var e: E := T(5); var x: int64 := ((e as int64) + 8) - (e as int64);
  if (e == T(5) && e != A) { x := x * 10 + 1; }
  var f: F := Q; x := x * 10 + (f as int64) + 1;
  PrintInt(x); PrintStr("\n"); return 0;
}
E
pruef ok "812"
exit $FAIL
