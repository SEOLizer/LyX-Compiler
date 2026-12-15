#!/usr/bin/env bash
# tests/tmr_sweep_111_test.sh -- VerifyIntegrity() (Sweep ueber die globalen
# @redundant-Variablen) wendet dieselbe Regel an wie der Voter: 2:1 heilt, 1/1/1
# bricht mit Meldung ab. Vorher schrieb der Sweep bei 1/1/1 den Wert von A still in
# B und C und gab 1 zurueck (gemessen). Geprueft wird die WIRKUNG: Rueckgabewert,
# Kopiewerte nach dem Aufruf und der Abbruch selbst.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# lauf NAME BODY ERWARTET -- ERWARTET ist die Ausgabe mit Leerzeichen, rc 0
lauf() {
  printf 'import src.std.io;\n@redundant var g: int64 := 11;\nfn main(): int64 {\n  var p: int64 := @g;\n  %s\n  return 0;\n}\n' "$2" > "$TMP/c.lyx"
  if ! "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c.bin" >/dev/null 2>&1; then no "$1" "uebersetzt nicht"; return; fi
  out="$("$TMP/c.bin" 2>/dev/null)"; rc=$?
  got="$(echo "$out" | tr '\n' ' ')"
  if [ $rc -eq 0 ] && [ "$got" = "$3 " ]; then ok "$1"; else no "$1" "rc=$rc got='$got' want='$3'"; fi
}

lauf gesund 'PrintLn(VerifyIntegrity()); PrintLn(peek64(p));' "0 11"
lauf zwei_eins_a_falsch 'poke64(p, 5); PrintLn(VerifyIntegrity()); PrintLn(peek64(p)); PrintLn(peek64(p + 4096));' "1 11 11"
lauf zwei_eins_b_falsch 'poke64(p + 4096, 5); PrintLn(VerifyIntegrity()); PrintLn(peek64(p + 4096));' "1 11"

# 1/1/1: Abbruch mit Meldung, rc != 0, nichts auf stdout nach dem Aufruf
printf 'import src.std.io;\n@redundant var g: int64 := 11;\nfn main(): int64 {\n  var p: int64 := @g;\n  poke64(p, 1); poke64(p + 4096, 2); poke64(p + 8192, 3);\n  PrintLn(VerifyIntegrity());\n  PrintLn(peek64(p));\n  return 0;\n}\n' > "$TMP/d.lyx"
if "$LYXC" --std-path="$ROOT" "$TMP/d.lyx" -o "$TMP/d.bin" >/dev/null 2>&1; then
  out="$("$TMP/d.bin" 2>"$TMP/d.err")"; rc=$?
  if [ $rc -ne 0 ] && grep -q "TMR ohne Mehrheit" "$TMP/d.err" && [ -z "$out" ]; then ok "111-bricht-ab"; else no "111-bricht-ab" "rc=$rc out='$out' err='$(head -c 100 "$TMP/d.err")'"; fi
else no "111-bricht-ab" "uebersetzt nicht"; fi

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
