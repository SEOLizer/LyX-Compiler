#!/usr/bin/env bash
# tests/tmr_is_tmr_2909_test.sh -- is_tmr(x) (#2909, LF-06/LF-07): Ergebnis 1 fuer eine
# @redundant-Variable, 0 fuer eine gewoehnliche, zur Uebersetzungszeit konstant. Ein
# Ausdruck statt Bezeichner bricht laut ab. Geprueft am Lauf auf x86 (lokal und global)
# und auf arm64 (nur Locals, weil globale @redundant dort noch abgelehnt werden).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# lauf NAME TARGET QUELLE ERWARTET
lauf() {
  printf '%s\n' "$3" > "$TMP/c.lyx"
  if ! "$LYXC" --std-path="$ROOT" --target="$2" "$TMP/c.lyx" -o "$TMP/c.$1" >/dev/null 2>&1; then no "$1" "uebersetzt nicht"; return; fi
  got="$("$TMP/c.$1" 2>/dev/null | tr '\n' ' ')"; rc=$?
  if [ "$got" = "$4 " ]; then ok "$1"; else no "$1" "got='$got' want='$4'"; fi
}

Q='import src.std.io;
@redundant var g: int64 := 4;
var plain_g: int64 := 5;
fn main(): int64 {
  @redundant var k: int64 := 11;
  var plain: int64 := 3;
  PrintLn(is_tmr(k));
  PrintLn(is_tmr(plain));
  PrintLn(is_tmr(g));
  PrintLn(is_tmr(plain_g));
  return 0;
}'
lauf x86-lokal-global linux "$Q" "1 0 1 0"

Q2='import src.std.io;
fn main(): int64 {
  @redundant var k: int64 := 11;
  var plain: int64 := 3;
  if is_tmr(k) { PrintLn(1); } else { PrintLn(0); }
  if is_tmr(plain) { PrintLn(1); } else { PrintLn(0); }
  return 0;
}'
lauf arm64-lokal linux-arm64 "$Q2" "1 0"
lauf riscv-lokal riscv64 "$Q2" "1 0"

# Ausdruck statt Bezeichner: laut abbrechen, kein Erzeugnis
printf 'import src.std.io;\nfn main(): int64 {\n  var a: int64 := 1;\n  PrintLn(is_tmr(a + 1));\n  return 0;\n}\n' > "$TMP/e.lyx"
if "$LYXC" --std-path="$ROOT" "$TMP/e.lyx" -o "$TMP/e.bin" >/dev/null 2>"$TMP/e.err"; then no "ausdruck-abgelehnt" "ohne Fehler"; else
  grep -q "Bezeichner" "$TMP/e.err" && ok "ausdruck-abgelehnt" || no "ausdruck-abgelehnt" "keine Meldung"; fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
