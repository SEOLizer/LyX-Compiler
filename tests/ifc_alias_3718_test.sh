#!/usr/bin/env bash
# tests/ifc_alias_3718_test.sh -- Aliasing, Container, Referenzen, Uebergaben (#3718).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/ifc_sonden.sh"
# §15.1: Referenz nach Alias-Schreibzugriff.
leck feld_alias 'type C = class { s: pchar; };
fn main(): int64 { var p: Geheim := "g"c; var a: C := new C(); var b: C := a; b.s := p; PrintLn(a.s); return 0; }'
leck feld_zugriff "$(m 'var f: int64[4]; var g: int64[4] := f; g[1] := z; PrintInt(f[2]);')"
leck zeiger_alias "$(m 'var buf: pchar := "xx"c; var zw: int64 := buf as int64; poke8(zw, z); PrintLn(buf);')"
leck alias_nach_schreiben "$(m 'var f: int64[4]; var g: int64[4]; var i: int64 := 0; while (i < 2) { g[1] := z; g := f; i := i + 1; } PrintInt(f[0]);')"
leck alias_im_struct 'type W = struct { puf: int64; };
fn main(): int64 { var z: Zahl := 7; var b: pchar := "xx"c; var w: W; w.puf := b as int64; poke8(w.puf, z); PrintLn(b); return 0; }'
leck rueckgabe_alias 'fn selbst(a: int64): int64 { return a; }
fn main(): int64 { var z: Zahl := 7; var b: pchar := "xx"c; var c: int64 := selbst(b as int64); poke8(c, z); PrintLn(b); return 0; }'
# Je Containerart eine Sonde.
leck array    "$(m 'var f: int64[4]; f[1] := z; PrintInt(f[0]);')"
leck literal  "$(m 'var f: int64[2] := [1, z]; PrintInt(f[0]);')"
leck map      "$(m 'var mm: Map<int64, int64>; mm[1] := z; PrintInt(mm[1]);')"
leck menge    "$(m 'var st: Set<int64> := {1, z}; PrintInt(1 in st);')"
leck dyn      "$(m 'var d: array; push(d, z); PrintInt(d[0]);')"
leck struktur 'type W = struct { a: int64; };
fn main(): int64 { var z: Zahl := 7; var w: W; w.a := z; var v: W := w; PrintInt(v.a); return 0; }'
leck klasse   'type C = class { a: int64; fn setze(v: int64) { self.a := v; } };
fn main(): int64 { var z: Zahl := 7; var c: C := new C(); c.setze(z); PrintInt(c.a); return 0; }'
# Uebergabe an einen Thread bzw. eine Warteschlange: ungeprueft, nie oeffentlich.
offen uebergabe 'import std.thread;
fn arbeit(a: int64): int64 { return 0; }
fn main(): int64 { var p: Geheim := "g"c; ThreadCreate(arbeit as int64, p as int64); return 0; }'
leck gemeinsam 'import std.thread;
var kanal: pchar := "x"c;
fn lies(a: int64): int64 { PrintLn(kanal); return 0; }
fn main(): int64 { var p: Geheim := "g"c; kanal := p; ThreadCreate(lies as int64, 0); return 0; }'
# Nachricht an eine Warteschlange, und was aus ihr kommt, ist nicht oeffentlich.
# Der std-Rumpf wird gelesen: sys_mq_timedsend ist eine registrierte Netzsenke.
leck warteschlange 'import std.mqueue;
fn main(): int64 { var p: Geheim := "g"c; MqSend(3, p as int64, 1, 0); return 0; }'
offen empfang 'import std.mqueue;
fn main(): int64 { var b: int64[8]; MqRecv(3, b as int64, 8, 0); PrintInt(b[0]); return 0; }'
rein kopie_wert "$(m 'var a: int64 := 1; var b: int64 := a; b := z; PrintInt(a);')"
rein getrennt   "$(m 'var f: int64[4]; var g: int64[4]; g[1] := z; PrintInt(f[0]);')"
exit $FAIL
