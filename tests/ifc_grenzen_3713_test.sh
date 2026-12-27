#!/usr/bin/env bash
# tests/ifc_grenzen_3713_test.sh -- unbekannte Aufrufe, FFI, asm, Rohspeicher, Funktionszeiger sind Vertrauensgrenzen (#3713).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/ifc_sonden.sh"
E='@cap(system.exit)
extern fn puts(s: pchar): int64 link "libc.so.6";'
# Je Umgehungsweg aus docs/ifc-bestand.md (T23..T29) eine Sonde.
leck  cast_int64  "$(m 'var a: int64 := p as int64; PrintLn(a as pchar);')"
offen rohspeicher "$(m 'var buf: int64 := 0; poke64(buf, z);')"
im_bericht rohspeicher_annahme 'IFC-Vertrauensannahme: Rohspeicher poke64'
offen roh_lesen   "$(m 'var a: int64 := 0; var v: int64 := peek64(a); PrintInt(v);')"
offen asm_block   "$(m 'var x: int64 := z; asm { "nop" : : in("rax", x) }')"
im_bericht asm_annahme 'IFC-Vertrauensannahme: asm'
offen fnzeiger    'fn s(x: pchar) { }
fn main(): int64 { var p: Geheim := "g"c; var h: fn(pchar): void := s; h(p); return 0; }'
im_bericht fnzeiger_annahme 'IFC-Vertrauensannahme: Aufruf ueber Funktionszeiger'
offen ffi         "$E
fn main(): int64 { var p: Geheim := \"g\"c; puts(p); return 0; }"
im_bericht ffi_annahme 'IFC-Vertrauensannahme: extern fn puts'
# Super-Aufruf und generischer Aufruf sind keine Luecke.
leck  super_ruf 'type B = class { virtual fn sag(s: pchar) { PrintLn(s); } };
type K = class extends B { override fn sag(s: pchar) { super.sag(s); } fn los(s: pchar) { super.sag(s); } };
fn main(): int64 { var p: Geheim := "g"c; var k: K := new K(); k.los(p); return 0; }'
# extern mit Parametertyp: die Deklaration belegt nichts.
offen ffi_typisiert "$T
@cap(system.exit)
extern fn nimm(s: Geheim): int64 link \"libc.so.6\";
fn main(): int64 { var p: Geheim := \"g\"c; nimm(p); return 0; }"
# Die Rueckgabe einer unbekannten Wirkung ist nicht oeffentlich.
offen ffi_rueckgabe '@cap(system.exit)
extern fn holen(): pchar link "libc.so.6";
fn main(): int64 { PrintLn(holen()); return 0; }'
# Ungekennzeichnete Aufrufe bleiben unbeanstandet.
rein  oeffentlich_ffi "$E
fn main(): int64 { var p: Geheim := \"g\"c; puts(\"x\"c); return 0; }"
# dlopen (T29) ist abgewiesen, unabhaengig von IFC.
bau 'fn main(): int64 { var h: int64 := dlopen("x"c, 1); return 0; }'
if [ $RC != 0 ]; then ok dlopen; else nok "dlopen: rc $RC"; fi
# strict: dieselbe Grenze ist ein Fehler.
PROFIL=strict
bau "$E
fn main(): int64 { var p: Geheim := \"g\"c; puts(p); return 0; }"
if [ $RC != 0 ] && grep -q '^LYX-FLOW-004' "$TMP/p.log"; then ok strict_ffi; else nok "strict_ffi: rc $RC $(zeig)"; fi
exit $FAIL
