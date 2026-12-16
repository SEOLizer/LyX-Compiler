#!/usr/bin/env bash
# tests/extern_f32_import_3249_test.sh — #3249: `extern fn` mit f32-Parametern und
# -Rueckgabe liefert falsche Werte, wenn die Deklaration in einer IMPORTIERTEN
# Unit steht (lokal richtig).
#
# Ursache: der Tabelleneintrag der extern fn hielt den Knotenindex der Deklaration,
# der nur im Knotenpool der deklarierenden Unit gilt; am Aufrufort las cg_nival ihn
# im Pool des Aufrufers, die Gleitkommamaske war Muell (f32-Argumente landeten in
# GP-Registern statt xmm0/xmm1). Jetzt steht der iVal selbst im Eintrag.
#
# Gemessen wird die WIRKUNG gegen libm (fmaxf, powf): lokal UND importiert muessen
# dieselben, richtigen Werte liefern. Ohne libm.so.6 wird uebersprungen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

if [ "$(uname -m)" != x86_64 ] || ! ldconfig -p 2>/dev/null | grep -q "libm.so.6 (libc6,x86-64)"; then
  echo "SKIP: kein x86-64-Linux mit libm.so.6"; exit 0
fi

DEKL='@cap(ui.display)
extern fn fmaxf(a: f32, b: f32): f32 link "libm.so.6";
@cap(ui.display)
extern fn powf(a: f32, b: f32): f32 link "libm.so.6";'
RUMPF='fn main(): int64 {
  var r: f32 := fmaxf(1.5, 2.5);
  var p: f32 := powf(2.0, 10.0);
  PrintLn((r * 100.0) as int64);
  PrintLn(p as int64);
  return 0;
}'

pruefe() { # name, Datei
  rm -f "$TMP/c"
  if ! (cd "$TMP" && "$LYXC" --std-path="$ROOT" -I "$TMP" "$2" -o "$TMP/c" >"$TMP/log" 2>&1); then
    echo "FAIL $1: uebersetzt nicht: $(grep -i error "$TMP/log" | head -2)"; FAIL=$((FAIL+1)); return
  fi
  got="$(timeout 10 "$TMP/c" 2>&1 | tr '\n' ' ')"
  if [ "$got" = "250 1024 " ]; then echo "PASS $1"; PASS=$((PASS+1))
  else echo "FAIL $1: erwartet '250 1024 ', bekam '$got'"; FAIL=$((FAIL+1)); fi
}

printf 'import src.std.io;\n%s\n%s\n' "$DEKL" "$RUMPF" > "$TMP/lokal.lyx"
pruefe "Deklaration in derselben Datei" lokal.lyx

printf 'unit fx;\n%s\n' "$(printf '%s\n' "$DEKL" | sed 's/^extern/pub extern/')" > "$TMP/fx.lyx"
printf 'import src.std.io;\nimport fx;\n%s\n' "$RUMPF" > "$TMP/importiert.lyx"
pruefe "Deklaration in importierter Unit" importiert.lyx

echo "PASS=$PASS FAIL=$FAIL"
[ $FAIL -eq 0 ]
