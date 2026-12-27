#!/usr/bin/env bash
# tests/ifc_kontrollfluss_3717_test.sh -- implizite Fluesse unter --flow=strict (#3717).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/ifc_sonden.sh"
PROFIL=strict
s() { m "$1"; }
# §15.1: geheimnisabhaengige Auswahl oeffentlicher Literale.
AUSWAHL="$(s 'var a: pchar := "n"c; if (StrEquals(p, "t"c)) { a := "j"c; } PrintLn(a);')"
leck auswahl "$AUSWAHL"
PROFIL=explicit
rein auswahl_explicit "$AUSWAHL"
PROFIL=strict
leck im_zweig   "$(s 'if (z == 7) { PrintLn("j"c); } else { PrintLn("n"c); }')"
leck schleife   "$(s 'var i: int64 := 0; while (i < z) { i := i + 1; } PrintInt(i);')"
leck fruehes_return "$(s 'if (z == 7) { return 0; } PrintLn("weiter"c);')"
leck brich      "$(s 'var i: int64 := 0; while (i < 3) { PrintInt(i); if (z == i) { break; } i := i + 1; }')"
leck weiter     "$(s 'var i: int64 := 0; var k: int64 := 0; while (i < 3) { i := i + 1; if (z == i) { continue; } k := k + 1; } PrintInt(k);')"
leck wirf       "$(s 'try { if (z == 7) { throw 1; } PrintLn("kein Wurf"c); } catch (e: int64) { }')"
leck aufgeschoben "$(s 'defer PrintLn("ende"c); if (z == 7) { return 1; }')"
leck auswahl_rueckgabe 'fn waehle(x: Zahl): pchar { if (x == 7) { return "a"c; } return "b"c; }
fn main(): int64 { var z: Zahl := 7; PrintLn(waehle(z)); return 0; }'
leck aufruf_im_zweig 'fn sag() { PrintLn("x"c); }
fn main(): int64 { var z: Zahl := 7; if (z == 7) { sag(); } return 0; }'
leck kurzschluss 'fn sag(): bool { PrintLn("x"c); return true; }
fn main(): int64 { var z: Zahl := 7; var b: bool := z == 7 && sag(); return 0; }'
leck wahl       "$(s 'switch (z) { case 1: { PrintLn("eins"c); break; } default: { PrintLn("x"c); break; } }')"
rein oeffentlich_verzweigt "$(s 'var i: int64 := 3; if (i == 3) { PrintLn("j"c); } while (i > 0) { i := i - 1; } PrintInt(i);')"
rein davor      "$(s 'PrintLn("vorher"c); if (z == 7) { z := 8; }')"
# Abbruch im Aufgerufenen: der Aufrufer laeuft nur bedingt weiter.
leck wirft_im_helfer 'fn t(z: Zahl) { if (z == 7) { throw 1; } }
fn main(): int64 { var z: Zahl := 7; try { t(z); PrintLn("x"c); } catch (e: int64) { } return 0; }'
leck exit_im_helfer 'fn t(z: Zahl) { if (z == 7) { exit(1); } }
fn main(): int64 { var z: Zahl := 7; t(z); PrintLn("x"c); return 0; }'
leck exit_zwei_ebenen 'var g: Zahl := 7;
fn t() { if (g == 7) { exit(1); } }
fn u() { t(); }
fn main(): int64 { u(); PrintLn("x"c); return 0; }'
exit $FAIL
