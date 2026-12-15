#!/usr/bin/env bash
# tests/try_catch_typed_2835_test.sh -- #2835: mehrere catch-Klauseln mit
# Typfilter ueber die Typkennung des geworfenen Werts.
#
# Vorher: sema wies mehrere catch-Klauseln ab, weil der Wurf keine Typkennung
# trug; der IR-Weg wies jede typisierte Klausel ausser int64 ab.
#
# Gemessen wird der WEG und die WIRKUNG, nicht nur der Rueckgabewert: jede
# Klausel zaehlt ihren eigenen Lauf in einer Zaehlervariable, so faellt auf,
# wenn eine NICHT passende Klausel mitlaeuft. Ziele: x86-64 (Referenz),
# arm64 und riscv64 unter qemu-user (derselbe IR-Weg). Rueckgabewerte bleiben
# in 0..255.
#
# Struct-Typen und Wuerfe ohne bestimmbaren Typ werden laut abgewiesen; das
# ist Teil der Pruefung (Ablehnungen).

cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/qemu.sh"
_g="$ROOT/tests/lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# Ein Fall: Name, Quelltext, erwarteter Rueckgabewert (= Exit-Code).
fall() {
  local name="$1" src="$2" erwartet="$3"
  printf '%s\n' "$src" > "$TMP/c.lyx"
  rm -f "$TMP/c_x86"
  if ! "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c_x86" >/dev/null 2>&1; then
    no "$name [x86-64]" "uebersetzt nicht"; return
  fi
  timeout 20 "$TMP/c_x86" >/dev/null 2>&1; local rc=$?
  if [ "$rc" != "$erwartet" ]; then no "$name [x86-64]" "rc=$rc erwartet $erwartet"; return; fi
  ok "$name [x86-64] rc=$rc"
  local tgt q
  for tgt in arm64 riscv64; do
    rm -f "$TMP/c_$tgt"
    "$LYXC" --std-path="$ROOT" --target=$tgt "$TMP/c.lyx" -o "$TMP/c_$tgt" >/dev/null 2>&1
    if [ ! -f "$TMP/c_$tgt" ]; then no "$name [$tgt]" "uebersetzt nicht"; continue; fi
    q="$QEMU_ARM64"; [ "$tgt" = riscv64 ] && q="$QEMU_RISCV64"
    if [ -z "$q" ]; then echo "SKIP $name [$tgt]: qemu fehlt"; continue; fi
    timeout 20 "$q" "$TMP/c_$tgt" >/dev/null 2>&1; rc=$?
    if [ "$rc" = "$erwartet" ]; then ok "$name [$tgt] rc=$rc"
    else no "$name [$tgt]" "rc=$rc erwartet $erwartet"; fi
  done
}

# Eine Ablehnung: der Compiler meldet Meldungsteil und erzeugt kein Programm.
fails() { # name, quelltext, erwarteter Meldungsteil
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP/c_rej"
  local msg; msg="$("$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c_rej" 2>&1)"
  if [ -f "$TMP/c_rej" ]; then no "$1" "uebersetzt, statt zu melden"; return; fi
  case "$msg" in
    *"$3"*) ok "$1" ;;
    *) no "$1" "Meldung ohne '$3': $(echo "$msg" | tail -1)" ;;
  esac
}

# 1) Auswahl nach Typ: die passende Klausel laeuft, unabhaengig von der Reihenfolge.
fall "int64-Wurf nimmt die int64-Klausel (vor ihr eine pchar-Klausel)" 'fn main(): int64 {
  var r: int64 := 0;
  try { throw 1; } catch (a: pchar) { r := 10; } catch (b: int64) { r := 20; }
  return r;
}' 20

fall "pchar-Wurf nimmt die pchar-Klausel (vor ihr eine int64-Klausel)" 'fn main(): int64 {
  var r: int64 := 0;
  try { throw "x"c; } catch (a: int64) { r := 20; } catch (b: pchar) { r := 10; }
  return r;
}' 10

# 2) Wegtest: jede Klausel zaehlt ihren eigenen Lauf. Nur die passende zaehlt.
fall "nur die passende Klausel laeuft (Zaehler je Klausel)" 'fn main(): int64 {
  var a: int64 := 0; var b: int64 := 0; var c: int64 := 0;
  try { throw 1; } catch (x: pchar) { a := a + 1; } catch (y: int64) { b := b + 1; } catch { c := c + 1; }
  return a * 100 + b * 10 + c;
}' 10

# 3) Die Klausel ohne Typ faengt, was keine typisierte fasst.
fall "untypisierte Klausel faengt den nicht passenden Wurf" 'fn main(): int64 {
  var r: int64 := 0;
  try { throw 1; } catch (a: pchar) { r := 10; } catch { r := 30; }
  return r;
}' 30

# 4) Wurf aus einer gerufenen Funktion, Auswahl ueber die Aufrufgrenze.
fall "Wurf aus gerufener Funktion nimmt die passende Klausel" 'fn F(): int64 { throw 7; return 0; }
fn main(): int64 {
  var r: int64 := 0;
  try { var x: int64 := F(); r := 1; } catch (a: pchar) { r := 10; } catch (b: int64) { r := 20; }
  return r;
}' 20

# 5) Nicht passend: finally laeuft, dann wird der Wurf an den aeusseren
#    Handler weitergereicht. Das finally schreibt in eine Zaehlervariable,
#    nicht per Ausgabe (siehe Bericht zum arm64-Zeilenumbruch in finally).
fall "nicht passend: finally laeuft, Wurf geht an den aeusseren catch" 'fn main(): int64 {
  var g: int64 := 0; var r: int64 := 0;
  try {
    try { throw 1; } catch (a: pchar) { r := 10; } finally { g := 5; }
  } catch { r := g + 40; }
  return r;
}' 45

# 6) Nicht passend ohne aeusseren Handler: unbehandelt, Abbruch mit 1.
fall "nicht passend in main ist unbehandelt (rc 1)" 'fn main(): int64 {
  try { throw 3; } catch (a: pchar) { return 9; }
  return 0;
}' 1

# 7) Gegenprobe: die Form des Bestands (eine Klausel int64, eine Klausel ohne
#    Typ) bleibt unveraendert -- sie faengt alles, ohne Typfilter.
fall "Bestand: einzelne catch (e: int64) faengt weiter alles" 'fn main(): int64 {
  var r: int64 := 0;
  try { throw 4; } catch (e: int64) { r := e; }
  return r;
}' 4

# 8) Laute Ablehnungen (FA-9): Ordnung, Doppelte, Struct, unbestimmbarer Wurf.
fails "untypisierte Klausel nicht zuletzt wird abgewiesen" 'fn main(): int64 {
  try { throw 1; } catch { } catch (a: pchar) { }
  return 0;
}' "muss die letzte Klausel sein"

fails "doppelter Typ in zwei Klauseln wird abgewiesen" 'fn main(): int64 {
  try { throw 1; } catch (a: int64) { } catch (b: int64) { }
  return 0;
}' "doppelte catch-Klausel"

fails "unbestimmbarer Wurftyp mit Typfilter wird abgewiesen" 'struct S { c: int64; }
fn main(): int64 {
  var s: S; s.c := 1;
  try { throw s.c; } catch (a: pchar) { } catch (b: int64) { }
  return 0;
}' "Wurftyp nicht bestimmbar"

fails "Struct-Klausel im Typfilter wird abgewiesen (Stufe B)" 'struct S { c: int64; }
fn main(): int64 {
  try { throw 1; } catch (a: S) { } catch (b: int64) { }
  return 0;
}' "Stufe B"

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
