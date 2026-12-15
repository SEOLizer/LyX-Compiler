#!/usr/bin/env bash
# tests/tmr_keine_mehrheit_2912_test.sh — @redundant ohne Mehrheit bricht ab (#2912).
# Vorher gewann still Kopie B und wurde nach A geschrieben. Geprueft werden alle
# Ein-Fehler-Faelle (heilen, Wert bleibt) und der Fall mit drei verschiedenen
# Kopien (Abbruch), je fuer eine lokale und eine globale Variable.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

lauf() { # name, lokal|global, a b c ("-" = unveraendert), erwartete ausgabe, rc
  local dekl="" lokal="  @redundant var k: int64 := 11;"
  if [ "$2" = global ]; then dekl="@redundant var k: int64 := 11;"; lokal=""; fi
  # Abstand der Kopien: lokal 8 im Rahmen, global CG_TMR_STRIDE (#2916)
  local step=8
  if [ "$2" = global ]; then step=4096; fi
  local pokes="" off=0 v
  for v in "$3" "$4" "$5"; do
    [ "$v" != - ] && pokes="$pokes poke64(p + $off, $v);"
    off=$((off + step))
  done
  printf 'import src.std.io;\n%s\nfn main(): int64 {\n%s\n  var p: int64 := @k;\n %s\n  PrintLn(k); PrintLn(peek64(p)); PrintLn(peek64(p + %s)); PrintLn(peek64(p + %s));\n  return 0;\n}\n' \
    "$dekl" "$lokal" "$pokes" "$step" "$((2 * step))" > "$TMP/c.lyx"
  rm -f "$TMP/c"
  if ! (cd "$ROOT" && "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c") >"$TMP/c.log" 2>&1; then
    no "$1" "compile: $(grep -i error "$TMP/c.log" | head -1)"; return
  fi
  got="$(timeout 5 "$TMP/c" 2>&1)"; rc=$?; got="$(echo "$got" | tr '\n' ' ')"
  if [ "$6" = 0 ]; then
    if [ $rc -eq 0 ] && [ "$got" = "$7 " ]; then ok "$1"; else no "$1" "rc=$rc '$got'"; fi
  else
    if [ $rc -ne 0 ] && echo "$got" | grep -q 'ohne Mehrheit'; then ok "$1"; else no "$1" "rc=$rc '$got'"; fi
  fi
}

for art in lokal global; do
  lauf "${art}_heil"      $art - - -  0 "11 11 11 11"
  lauf "${art}_a_kaputt"  $art 1 - -  0 "11 11 11 11"
  lauf "${art}_b_kaputt"  $art - 2 -  0 "11 11 11 11"
  lauf "${art}_c_kaputt"  $art - - 3  0 "11 11 11 11"
  lauf "${art}_drei_verschieden" $art 1 2 3  1 ""
done

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
