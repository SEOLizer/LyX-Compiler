#!/usr/bin/env bash
# tests/tmr_register_2924_test.sh -- @redundant(register) (#2924): drei Kopien dauerhaft in
# r12..r14, Voter beim Lesen, Heilung im Register. Geprueft wird der WERT:
#   ohne Fehler 12; ein Fehler (Bit 0) in JEDER Kopie wird geheilt -> 12;
#   Heilung selbst: r12 kippen, lesen, r13 kippen, lesen -> 12 (ohne Heilung waeren zwei
#   Kopien gleich falsch und die Mehrheit 13). Zwei gleich verfaelschte Kopien ergeben 13
#   -- das ist die Grenze der Mehrheit, die #2922 aufloesen soll (hier dokumentiert).
# Ablehnungen sind laut: asm im Funktionsrumpf, @x auf die Variable, zwei solche Variablen,
# TmrFaultR* ohne --tmr-fault, IR-Ziele. Vor dem Fix (alter Compiler) scheitern die
# Erfolgsfaelle schon an der unbekannten Syntax.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# prog BODY -> Quelle mit der Funktion f (Registerkopie k=11, +1) und main
prog() {
  printf 'import src.std.io;\nfn f(): int64 {\n  @redundant(register) var k: int64 := 11;\n  k := k + 1;\n  %s\n  return k;\n}\nfn main(): int64 {\n  PrintLn(f());\n  return 0;\n}\n' "$1"
}
# erfolg NAME BODY ERWARTET
erfolg() {
  prog "$2" > "$TMP/$1.lyx"
  if ! "$LYXC" --std-path="$ROOT" --target=linux --tmr-fault "$TMP/$1.lyx" -o "$TMP/$1" >"$TMP/$1.err" 2>&1; then no "$1" "uebersetzt nicht: $(head -c 160 "$TMP/$1.err")"; return; fi
  got="$("$TMP/$1" 2>/dev/null | tr '\n' ' ')"
  if [ "$got" = "$3 " ]; then ok "$1"; else no "$1" "got='$got' want='$3'"; fi
}
# laut NAME QUELLE MUSTER [FLAGS]
laut() {
  printf '%s\n' "$2" > "$TMP/$1.lyx"
  if "$LYXC" --std-path="$ROOT" --target=${4:-linux} $5 "$TMP/$1.lyx" -o "$TMP/$1.bin" >/dev/null 2>"$TMP/$1.err"; then no "$1" "ohne Fehler"; return; fi
  grep -q "$3" "$TMP/$1.err" && ok "$1" || no "$1" "keine Meldung mit '$3': $(head -c 160 "$TMP/$1.err")"
}

erfolg ohne-fehler ''                                 "12"
erfolg fehler-r12  'TmrFaultR12();'                    "12"
erfolg fehler-r13  'TmrFaultR13();'                    "12"
erfolg fehler-r14  'TmrFaultR14();'                    "12"
erfolg heilung-im-register 'TmrFaultR12(); var a: int64 := k; TmrFaultR13();' "12"

laut fault-ohne-schalter 'import src.std.io;
fn main(): int64 {
  TmrFaultR12();
  return 0;
}' "tmr-fault"  linux ""
laut asm-im-rumpf 'import src.std.io;
fn f(): int64 {
  @redundant(register) var k: int64 := 11;
  asm { "nop" }
  return k;
}
fn main(): int64 { return f(); }' "asm"
laut zwei-variablen 'import src.std.io;
fn f(): int64 {
  @redundant(register) var a: int64 := 1;
  @redundant(register) var b: int64 := 2;
  return a + b;
}
fn main(): int64 { return f(); }' "hoechstens eine"
laut adresse-x 'import src.std.io;
fn f(): int64 {
  @redundant(register) var k: int64 := 11;
  var p: int64 := @k;
  return p;
}
fn main(): int64 { return f(); }' "@x"
laut arm64-abgelehnt 'import src.std.io;
fn f(): int64 {
  @redundant(register) var k: int64 := 11;
  return k;
}
fn main(): int64 { return f(); }' "nur auf --target=linux" arm64

echo "---"
echo "$PASS PASS, $FAIL FAIL"
[ $FAIL -eq 0 ]
