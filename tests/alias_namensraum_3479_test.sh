#!/usr/bin/env bash
# tests/alias_namensraum_3479_test.sh -- #3479: gleichnamige pub-Funktionen zweier
# Units rufen auf arm64 und riscv64 je die EIGENE Fassung: ueber den Alias,
# aus der Unit selbst, ohne Alias neben einer aliasierten, mit je eigenem
# Vorgabewert und mit verschachteltem Aufruf im Argument.
# Vor dem Fix: arm64/riscv64 "nicht eindeutig", kein Erzeugnis.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then echo "FAIL qemu fuer arm64/riscv fehlt -- NICHT gemessen"; exit 1; fi

cat > "$TMP/eins4.lyx" <<'L'
unit eins4;
pub fn Wert(a: int64 = 1): int64 { return 10 + a; }
pub fn Innen(): int64 { return Wert(); }
L
cat > "$TMP/zwei4.lyx" <<'L'
unit zwei4;
pub fn Wert(a: int64 = 2, b: int64 = 3): int64 { return 100 + a * 10 + b; }
pub fn Innen(): int64 { return Wert(); }
L
cat > "$TMP/drei4.lyx" <<'L'
unit drei4;
pub fn Wert(): int64 { return 7; }
L
cat > "$TMP/a.lyx" <<'L'
import eins4 as e;
import zwei4 as z;
import std.io;
fn p(x: int64) { PrintStr(IntToStr(x)); PrintStr(" "); }
fn main(): int64 {
  p(e.Wert()); p(z.Wert()); p(e.Wert(5)); p(z.Wert(e.Wert(), 9)); p(e.Innen()); p(z.Innen());
  PrintStr("\n");
  return 0;
}
L
cat > "$TMP/b.lyx" <<'L'
import drei4;
import zwei4 as z;
import std.io;
fn p(x: int64) { PrintStr(IntToStr(x)); PrintStr(" "); }
fn main(): int64 {
  p(Wert()); p(z.Wert()); p(z.Innen());
  PrintStr("\n");
  return 0;
}
L
cat > "$TMP/c.lyx" <<'L'
import eins4 as e;
import std.io;
fn p(x: int64) { PrintStr(IntToStr(x)); PrintStr(" "); }
fn Wert(): int64 { return 99; }
fn main(): int64 {
  p(e.Wert()); p(Wert());
  PrintStr("\n");
  return 0;
}
L
declare -A SOLL=( [c]="11 99 " [a]="11 123 15 219 11 123 " [b]="7 123 123 " )
# x86 fehlt hier: dort binden Vorgaben und Aufrufe innerhalb einer aliasierten
# Unit noch falsch (eigener Befund); den einfachen Fall prueft alias_namensraum_3442.
for t in arm64 riscv; do
  case $t in arm64) tg="--target=arm64"; run="$QEMU_ARM64";; riscv) tg="--target=riscv64"; run="$QEMU_RISCV64";; esac
  for f in a b c; do
    if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" $tg $f.lyx -o "$TMP/${f}_$t" ) >"$TMP/${f}_$t.log" 2>&1; then
      nok "[$t] $f: uebersetzt nicht: $(tail -3 "$TMP/${f}_$t.log")"; continue; fi
    aus="$( ( ulimit -v 400000; timeout 60 $run "$TMP/${f}_$t" ) 2>&1 | tr -d '\n')"
    if [ "$aus" = "${SOLL[$f]}" ]; then ok "[$t] $f = $aus"; else nok "[$t] $f = '$aus' statt '${SOLL[$f]}'"; fi
  done
done
echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
