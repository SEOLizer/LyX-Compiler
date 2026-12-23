#!/usr/bin/env bash
# tests/enum_marke_3840_test.sh — #3840: Nutzlast-Enums: `==`/`!=` gegen eine
# Variante ohne Nutzlast, `switch` ueber Varianten, Erzeugung auf Modulebene.
# Gemessen wird die AUSGABE auf x86-64 (-O0/-O2), arm64 und riscv64.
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
enum E { Ok(int64), Paar(int64, f64), Nix, Aus }
enum G { H(int64) = 3000000000, I = 3000000001 }
var g: E := Ok(7);
var h: E := E.Nix;
fn art(e: E): int64 {
  switch (e) { case Ok: { return 1; } case Paar: { return 2; } case E.Nix: { return 3; } default: { return 4; } }
  return 0;
}
fn b(x: bool): pchar { if (x) { return "j"c; } return "n"c; }
fn main(): int64 {
  var a: E := Ok(5); var p: E := Paar(1, 2.5); var c: E := Nix; var d: E := Aus;
  PrintInt(art(a)); PrintInt(art(p)); PrintInt(art(c)); PrintInt(art(d));
  PrintStr(b(c == Nix)); PrintStr(b(a == Nix)); PrintStr(b(a != E.Nix)); PrintStr(b(Aus == d));
  PrintStr(b(g == Nix)); PrintStr(b(h == Nix)); PrintStr(b(c != Nix));
  match g { case Ok(v) => { PrintInt(v); } case _ => { PrintStr("-"c); } }
  g := Nix; PrintInt(art(g));
  var z: G := I; if (z == I) { PrintStr("j"c); }
  switch (z) { case H: { PrintStr("H"c); break; } case I: { PrintStr("I"c); break; } default: { PrintStr("?"c); break; } }
  PrintLn(""c);
  return 0;
}
EOT
SOLL="1234jnjjnjn73jI"

for z in linux linux:-O2 arm64:${QEMU_ARM64:-qemu-fehlt} riscv64:${QEMU_RISCV64:-qemu-fehlt}; do
  t=${z%%:*}; q=${z#*:}; opt=""; [ "$q" = "-O2" ] && { opt=-O2; q=""; }; [ "$q" = linux ] && q=""
  if [ "$q" = qemu-fehlt ]; then echo "SKIP $t: qemu fehlt"; continue; fi
  if ! "$LYXC" "$TMP/m.lyx" --std-path="$ROOT" --target="$t" $opt -o "$TMP/m.bin" > "$TMP/c.log" 2>&1; then
    bad "$t $opt: uebersetzt nicht: $(grep -im1 error "$TMP/c.log")"; continue; fi
  got=$(timeout 20 $q "$TMP/m.bin")
  if [ "$got" = "$SOLL" ]; then ok "$t $opt"; else bad "$t $opt: '$got'"; fi
done
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
