#!/usr/bin/env bash
# tests/ifc_std_3713_test.sh -- std wird aus dem Quelltext zusammengefasst (#3713,
# #3716): ein Geheimnis durch std-Helfer bleibt ein Befund, oeffentliche Daten
# auf demselben Weg bleiben ohne Befund (beide Profile).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/ifc_sonden.sh"
# paar NAME IMPORT RUMPF CODE: @Q@ ist einmal das Geheimnis, einmal ein Literal.
# Mit Literal nie 001..003. Ein 004 bleibt moeglich: std-Helfer lesen Speicher.
paar() {
  for PROFIL in explicit strict; do
    leck "${1}_geheim_$PROFIL" "$2
$(m "${3//@Q@/p}")" "$4"
    bau "$2
$(m "${3//@Q@/'"x"c'}")"
    if grep -q '^IFC-Profil' "$TMP/p.log" && ! grep -q '^LYX-FLOW-00[123]' "$TMP/p.log"; then ok "${1}_offen_$PROFIL"; else nok "${1}_offen_$PROFIL: rc $RC $(zeig)"; fi
  done
}
paar reverse 'import std.string;' 'PrintLn(StrReverse(@Q@));' 001
paar gross   'import std.string;' 'var d: pchar := alloc(64) as pchar; StrToUpper(d, @Q@); PrintLn(d);' 001
paar netz    'import std.string;
import std.net.http;' 'var n: pchar := StrFirstCharToUpper(@Q@); HTTPPost("h"c, "/"c, n as int64, 1);' 001
# main vor dem Helfer.
for PROFIL in explicit strict; do
  leck "helfer_spaeter_$PROFIL" "$(m 'PrintLn(spaet(p));')
fn spaet(s: pchar): pchar { return s; }"
done
# Zeiger zuerst abgelegt, Puffer danach gefuellt.
PROFIL=explicit
leck spaet_gefuellt "import std.alloc;
$(m 'var kiste: int64 := alloc(8); var buf: int64 := alloc(64); poke64(kiste, buf); poke8(buf, StrCharAt(p, 0)); PrintInt(peek8(peek64(kiste)));')"
# Was eine fremde Funktion in einen Puffer schreibt, ist nicht oeffentlich.
offen ffi_puffer 'import std.alloc;
@cap(system.exit)
extern fn fuelle(b: int64): int64 link "libc.so.6";
fn main(): int64 { var buf: int64 := alloc(8); fuelle(buf); PrintInt(peek8(buf)); return 0; }'
paar io_print 'import std.io;' 'Print(@Q@);' 001
# ... und durch einen Funktionszeiger oder asm.
PROFIL=explicit
offen zeiger_puffer 'import std.alloc;
fn fuelle(b: int64) { }
fn main(): int64 { var buf: int64 := alloc(8); var h: fn(int64): void := fuelle; h(buf); PrintInt(peek8(buf)); return 0; }'
offen asm_puffer 'import std.alloc;
fn main(): int64 { var buf: int64 := alloc(8); asm { "nop" : : in("rax", buf) } PrintInt(peek8(buf)); return 0; }'
# Eine Konstante an einem nicht modellierten Aufruf bleibt oeffentlich.
rein konstante 'con N: int64 := 64;
fn main(): int64 { var a: int64 := sys_socket(N, 1, 0); PrintInt(N); return 0; }'
exit $FAIL
