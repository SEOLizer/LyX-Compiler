#!/usr/bin/env bash
# tests/methode_aufschub_4149_test.sh -- #4149: eine Methode erbte auf x86 den
# Aufschub-Zustand der zuvor uebersetzten Funktion. Hatte die ein lokales
# `[N]Struct`, lief dessen Freigabe im Epilog der Methode (SIGSEGV). Ausserdem
# hatte eine Methode keinen Landepunkt: `defer` lief bei einem Wurf aus der
# Tiefe nicht.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/fall_ziele.sh"
quelle erbe m.lyx <<'LYX'
import std.io;
type S = struct { c: int64; };
fn voll(): int64 { var f: [4]S; f[3].c := 5; return 55; }
type H = class { a: [4]S; fn g(): int64 { self.a[3].c := 3; var z: S := self.a[3]; return z.c; } };
fn main(): int64 { var h: H := new H(); PrintInt(voll()); PrintInt(h.g()); return 0; }
LYX
fall erbe 553
quelle wurf m.lyx <<'LYX'
import std.io;
fn tief() { throw 1; }
type H = class { x: int64;
  fn g() { defer PrintInt(self.x); tief(); }
  fn r(): int64 { defer PrintInt(self.x); return 8; } };
fn main(): int64 {
  var h: H := new H(); h.x := 7;
  try { h.g(); } catch (e: int64) { PrintInt(e); }
  try { PrintInt(h.r()); tief(); } catch (e: int64) { PrintInt(e); }
  return 0;
}
LYX
fall wurf 71781
ende
