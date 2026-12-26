#!/usr/bin/env bash
# tests/align_lyu_4034_test.sh -- #4034: @align(N) einer Modulvariablen ueberlebt
# die .lyu (ohne Quelle; x86-64 mit --with-objcode, arm64/riscv64 mit IR) --
# gemessen wird die Adresse. @accuracy/@numeric im @if: toter Zweig ohne
# Wirkung, genommener Zweig gemeldet (auch in einer Unit).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac
. "$ROOT/tests/lib/lyxc_guard.sh"; . "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=1; }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi
cat > "$TMP/alu.lyx" <<'LYX'
unit alu;
pub var pad9: int64;
@align(512) pub var UA: int64 := 3;
@align(4096) var UP: int64;
pub fn pa(): int64 { return @UP % 4096; }
pub fn ua(): int64 { return @UA % 512; }
LYX
cat > "$TMP/m.lyx" <<'LYX'
import alu;
var q: int64;
@align(64) var z: int64;
var q2: int64;
fn main(): int64 { PrintLn(@UA % 512); PrintLn(ua()); PrintLn(pa()); PrintLn(@z % 64); PrintLn(UA); return 0; }
LYX
for t in x86 arm64 riscv64; do
  mkdir "$TMP/$t"; cp "$TMP/alu.lyx" "$TMP/m.lyx" "$TMP/$t/"
  z="--target=$t"; obj=""; q=""
  case $t in x86) z=""; obj="--with-objcode" ;; arm64) q="$QEMU_ARM64" ;; riscv64) q="$QEMU_RISCV64" ;; esac
  (cd "$TMP/$t" && "$LYXC" alu.lyx --compile-unit $obj $z --std-path="$ROOT" -o alu.lyu) > "$TMP/c.log" 2>&1
  rm -f "$TMP/$t/alu.lyx"
  (cd "$TMP/$t" && "$LYXC" m.lyx -I . $z --std-path="$ROOT" -o p) >> "$TMP/c.log" 2>&1
  o="$(cd "$TMP/$t" && timeout 20 $q ./p | tr '\n' ' ')"
  [ "${o% }" = "0 0 0 0 3" ] && pass "$t: @align aus der .lyu" || fail "$t: [$o] $(grep -iE 'error' "$TMP/c.log" | head -3)"
done

printf '@if (1 == 0) {\n  @accuracy(abs: 0.001) fn a(x: f64): f64 { return x; }\n  @numeric(mode: precision, bits: 24) fn b(x: f64): f64 { return x; }\n}\nfn main(): int64 { PrintLn(1); return 0; }\n' > "$TMP/dead.lyx"
"$LYXC" "$TMP/dead.lyx" --std-path="$ROOT" -o "$TMP/dead" > "$TMP/c.log" 2>&1 && [ "$("$TMP/dead")" = 1 ] && pass "toter Zweig ohne Wirkung" || fail "toter Zweig: $(grep -iE 'error|NUM0' "$TMP/c.log" | head -2)"
abgewiesen() { # name, meldung, datei
  if "$LYXC" "$3" --std-path="$ROOT" -I "$TMP" -o "$TMP/x" > "$TMP/c.log" 2>&1; then fail "$1: angenommen"
  elif grep -qF -- "$2" "$TMP/c.log"; then pass "$1"; else fail "$1: $(grep -m1 -iE 'error|NUM0' "$TMP/c.log")"; fi
}
printf '@if (1 == 1) {\n  @numeric(mode: precision, bits: 24) fn b(x: f64): f64 { return x; }\n}\nfn main(): int64 { return 0; }\n' > "$TMP/live.lyx"
# #4103: num im @if erreicht die Regelpruefung (vorher NUM005 "nur oberste Ebene").
abgewiesen "genommener Zweig meldet NUM006" NUM006 "$TMP/live.lyx"
printf '@if (1 == 1) {\n  @accuracy(abs: 0.001) fn a(x: f64): f64 { return x; }\n}\nfn main(): int64 { return 0; }\n' > "$TMP/live2.lyx"
abgewiesen "genommener Zweig ohne Profil meldet NUM001" NUM001 "$TMP/live2.lyx"
printf 'unit nu;\n@if (1 == 1) {\n  @numeric(mode: precision, bits: 24) pub fn b(x: f64): f64 { return x; }\n}\n' > "$TMP/nu.lyx"
printf 'import nu;\nfn main(): int64 { return 0; }\n' > "$TMP/inu.lyx"
abgewiesen "importierte Unit, genommener Zweig" NUM006 "$TMP/inu.lyx"
printf '@if (1 == 0) {\n  @numeric(mode: precision, bits: 24);\n}\nfn main(): int64 { return 0; }\n' > "$TMP/ud.lyx"
abgewiesen "Unit-Direktive im @if bleibt abgewiesen" "Kopf der Unit" "$TMP/ud.lyx"
printf '@numeric(mode: precision, bits: 24);\nfn g(): int64 { return 1; }\n@if (1 == 0) {\n  @accuracy(abs: 0.001) fn f(x: f64): f64 { return x; }\n}\nfn main(): int64 { return 0; }\n' > "$TMP/tot.lyx"
# #3649: eine Direktive, die keine Funktion erreicht, ist eine Warnung -- das
# Profil selbst ist seit #3655 freigegeben, abzuweisen ist nichts.
"$LYXC" "$TMP/tot.lyx" --std-path="$ROOT" -o "$TMP/tot" > "$TMP/c.log" 2>&1 && "$TMP/tot" && grep -qF "erreicht keine Funktion" "$TMP/c.log" \
  && pass "Unit-Direktive mit nur toten Funktionen: Warnung" || fail "Unit-Direktive mit nur toten Funktionen: $(grep -m2 -iE 'warning|error|NUM0' "$TMP/c.log")"
# #3814: `num` aus einem Import bleibt auch im @if ein fremder Typ.
printf 'unit nt;\npub type num = struct { a: int64; };\n' > "$TMP/nt.lyx"
printf 'import nt;\n@if (1 == 1) {\n  fn f(): int64 { var x: num; x.a := 3; return x.a; }\n}\nfn main(): int64 { PrintLn(f()); return 0; }\n' > "$TMP/nm.lyx"
"$LYXC" "$TMP/nm.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/nm" > "$TMP/c.log" 2>&1 && [ "$("$TMP/nm")" = 3 ] && pass "importierter Typ num im @if" || fail "num im @if: $(grep -m1 -iE 'error|NUM0' "$TMP/c.log")"
[ "$FAIL" = 0 ] && echo "ALL PASS"
exit $FAIL
