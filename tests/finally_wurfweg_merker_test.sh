#!/usr/bin/env bash
# tests/finally_wurfweg_merker_test.sh -- Ausnahmemerker im finally und in
# Defers auf dem Wurfweg (IR-Weg, arm64/riscv64; x86-64 als Referenz).
#
# Defekt: der Merker __lyx_exn_pend stand waehrend eines finally (Weiterwurf)
# und waehrend der Defers auf 1. Jeder Aufruf darin -- auch in einer
# Funktion des Moduls, etwa PrintStrLn -- wurde beim Rueckkehrpunkt als Wurf
# gewertet und brach den Rahmen ab. Gemessen: PrintStrLn schrieb "fin" ohne
# Zeilenende. Zweitens ueberschrieb ein Fang im finally den Wert der
# laufenden Ausnahme.
#
# Gemessen wird die Ausgabe (vollstaendig) und der Rueckgabewert.

cd "$(dirname "$0")/.." || exit 1
ROOT="$(pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/qemu.sh"
_g="$ROOT/tests/lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# Ein Fall: Name, Quelltext, erwartete Ausgabe, erwarteter Rueckgabewert.
fall() {
  local name="$1" src="$2" erwartet="$3" rc_erw="$4"
  printf '%s\n' "$src" > "$TMP/c.lyx"
  local tgt q out rc
  for tgt in x86-64 arm64 riscv64; do
    rm -f "$TMP/c_$tgt"
    local ziel="--target=$tgt"; [ "$tgt" = x86-64 ] && ziel=""
    "$LYXC" --std-path="$ROOT" $ziel "$TMP/c.lyx" -o "$TMP/c_$tgt" >/dev/null 2>&1
    if [ ! -f "$TMP/c_$tgt" ]; then no "$name [$tgt]" "uebersetzt nicht"; continue; fi
    if [ "$tgt" = x86-64 ]; then q=""
    elif [ "$tgt" = arm64 ]; then q="$QEMU_ARM64"
    else q="$QEMU_RISCV64"; fi
    if [ -n "$q" ] && [ -z "$q" ]; then :; fi
    if [ "$tgt" != x86-64 ] && [ -z "$q" ]; then echo "SKIP $name [$tgt]: qemu fehlt"; continue; fi
    out="$(timeout 20 $q "$TMP/c_$tgt" 2>/dev/null)"; rc=$?
    if [ "$out" = "$erwartet" ] && [ "$rc" = "$rc_erw" ]; then ok "$name [$tgt]"
    else no "$name [$tgt]" "rc=$rc Ausgabe [$(printf %s "$out" | tr '\n' '|')] erwartet rc=$rc_erw [$(printf %s "$erwartet" | tr '\n' '|')]"; fi
  done
}

I='import src.std.io;'

# 1) Weiterwurf nach finally mit Bibliotheksaufruf: die Zeile muss vollstaendig kommen.
fall "finally ruft PrintStrLn, dann unbehandelt" "$I
fn main(): int64 { try { throw 1; } finally { PrintStrLn(\"fin\"c); } return 0; }" "fin" 1

# 2) Verschachtelt: finally ohne Zeilenende-Verlust, aeusserer catch sieht den Wurf.
fall "verschachtelt: finally mit Ausgabe, aeusseres catch" "$I
fn main(): int64 { try { try { throw 1; } finally { PrintStrLn(\"fin\"c); } } catch { PrintStrLn(\"outer\"c); } return 0; }" "fin
outer" 0

# 3) Defer auf dem Wurfweg mit Ausgabe, vor dem catch.
fall "defer mit Ausgabe auf dem Wurfweg, dann catch" "$I
fn G(): int64 { defer PrintStrLn(\"d\"c); throw 2; return 0; }
fn main(): int64 { try { G(); } catch { PrintStrLn(\"c\"c); } return 0; }" "d
c" 0

# 4) Der Wert der laufenden Ausnahme bleibt, auch wenn das finally eine
#    gefangene Ausnahme in einer Funktion erzeugt.
fall "Wert bleibt: finally fangt intern, aeusseres catch liest 42" "$I
fn Innen(): int64 { var r: int64 := 0; try { throw 5; } catch (e: int64) { r := 1; } return r; }
fn main(): int64 { try { try { throw 42; } finally { Innen(); } } catch (e: int64) { return e; } return 0; }" "" 42

# 5) Typfilter mit finally, Weiterwurf: die passende Klausel darueber faengt den Wert.
fall "Typfilter: finally, dann passende Klausel darueber" "$I
fn main(): int64 {
  var r: int64 := 0;
  try { try { throw 7; } catch (a: pchar) { r := 1; } finally { PrintStrLn(\"f\"c); } } catch (b: int64) { r := b; }
  return r;
}" "f" 7

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
