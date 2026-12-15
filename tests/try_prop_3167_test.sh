#!/bin/bash
# tests/try_prop_3167_test.sh -- #3167: Postfix `e?` als Fehlerweitergabe eines
# ResultInt64 (std/result.lyx). Ist der Wert ein Fehler, kehrt die umgebende
# Funktion mit genau diesem Ergebnis zurueck; sonst liefert `e?` den value.
#
# Gemessen wird am Rueckgabewert und am Fehlercode, der durch zwei Ebenen
# unveraendert ankommen muss. Ziele: x86-64 (Referenz), arm64 und riscv64
# unter qemu-user (gemeinsamer IR-Weg). Ablehnungen (`?` in einer Funktion ohne
# ResultInt64, `?` auf einem int64) werden laut geprueft.
cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/qemu.sh"
_g="$ROOT/tests/lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# Ein Fall: Name, Quelltext, erwarteter Rueckgabewert (= Exit-Code, 0..255).
fall() {
  local name="$1" src="$2" erwartet="$3"
  printf '%s\n' "$src" > "$TMP/c.lyx"
  rm -f "$TMP/c_x86"
  if ! "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c_x86" >/dev/null 2>&1; then
    no "$name [x86-64]" "uebersetzt nicht"; return
  fi
  "$TMP/c_x86" >/dev/null 2>&1; local rc=$?
  if [ "$rc" = "$erwartet" ]; then ok "$name [x86-64] rc=$rc"; else no "$name [x86-64]" "rc=$rc erwartet $erwartet"; fi
  for tgt in arm64 riscv64; do
    local q
    if [ "$tgt" = arm64 ]; then q="$QEMU_ARM64"; else q="$QEMU_RISCV64"; fi
    if [ -z "$q" ]; then echo "SKIP $name [$tgt]: qemu fehlt"; continue; fi
    rm -f "$TMP/c_$tgt"
    if ! "$LYXC" --std-path="$ROOT" --target=$tgt "$TMP/c.lyx" -o "$TMP/c_$tgt" >/dev/null 2>&1; then
      no "$name [$tgt]" "uebersetzt nicht"; continue
    fi
    "$q" "$TMP/c_$tgt" >/dev/null 2>&1; rc=$?
    if [ "$rc" = "$erwartet" ]; then ok "$name [$tgt] rc=$rc"; else no "$name [$tgt]" "rc=$rc erwartet $erwartet"; fi
  done
}

# Eine Ablehnung: der Compiler meldet den Teil und erzeugt kein Programm.
fails() { # name, quelltext, erwarteter Meldungsteil
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP/c_rej"
  local msg; msg="$("$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c_rej" 2>&1)"
  if [ -f "$TMP/c_rej" ]; then no "$1" "uebersetzt, statt zu melden"; return; fi
  case "$msg" in
    *"$3"*) ok "$1" ;;
    *) no "$1" "Meldung ohne '$3': $(echo "$msg" | tail -n 1)" ;;
  esac
}

fall "Erfolg: e? liefert den value" 'import std.result;
fn Halbe(v: int64): ResultInt64 {
  if (v % 2 != 0) { return ErrInt64(7); }
  return OkInt64(v / 2);
}
fn Doppel(v: int64): ResultInt64 {
  var h: int64 := Halbe(v)?;
  return OkInt64(h * 2 + 1);
}
fn Run(v: int64): ResultInt64 {
  var d: int64 := Doppel(v)?;
  return OkInt64(d + 100);
}
fn main(): int64 {
  var ok: ResultInt64 := Run(8);
  return ok.value - 100 + 1;
}' 10

fall "Fehler: zwei Ebenen reichen den Fehlercode unveraendert durch" 'import std.result;
fn Halbe(v: int64): ResultInt64 {
  if (v % 2 != 0) { return ErrInt64(7); }
  return OkInt64(v / 2);
}
fn Doppel(v: int64): ResultInt64 {
  var h: int64 := Halbe(v)?;
  return OkInt64(h * 2 + 1);
}
fn Run(v: int64): ResultInt64 {
  var d: int64 := Doppel(v)?;
  return OkInt64(d + 100);
}
fn main(): int64 {
  var bad: ResultInt64 := Run(3);
  if (bad.success) { return 99; }
  return bad.error_code;
}' 7

fall "Fehler: die Funktion endet sofort, der Rest laeuft nicht" 'import std.result;
var lauf: int64 := 0;
fn Halbe(v: int64): ResultInt64 {
  if (v % 2 != 0) { return ErrInt64(5); }
  return OkInt64(v / 2);
}
fn Run(v: int64): ResultInt64 {
  var h: int64 := Halbe(v)?;
  lauf := 1;
  return OkInt64(h);
}
fn main(): int64 {
  var r: ResultInt64 := Run(3);
  return lauf * 100 + r.error_code;
}' 5

fall "zwei ?-Stellen in einem Ausdruck: die erste Fehlerstelle gewinnt" 'import std.result;
fn Halbe(v: int64): ResultInt64 {
  if (v % 2 != 0) { return ErrInt64(v); }
  return OkInt64(v / 2);
}
fn Summe(a: int64, b: int64): ResultInt64 {
  var s: int64 := Halbe(a)? + Halbe(b)?;
  return OkInt64(s);
}
fn main(): int64 {
  var r1: ResultInt64 := Summe(8, 4);
  var r2: ResultInt64 := Summe(5, 7);
  if (!r1.success) { return 1; }
  if (r1.value != 6) { return 2; }
  return r2.error_code;
}' 5

fails "? in einer Funktion ohne ResultInt64 wird abgewiesen" 'import std.result;
fn Halbe(v: int64): ResultInt64 { return OkInt64(v / 2); }
fn main(): int64 {
  var h: int64 := Halbe(4)?;
  return h;
}' "nur in einer Funktion, die ResultInt64 zurueckgibt"

fails "? auf einem int64 wird abgewiesen" 'import std.result;
fn Zahl(): int64 { return 4; }
fn Run(): ResultInt64 {
  var h: int64 := Zahl()?;
  return OkInt64(h);
}
fn main(): int64 { var r: ResultInt64 := Run(); return r.value; }' "braucht einen ResultInt64-Operanden"

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
