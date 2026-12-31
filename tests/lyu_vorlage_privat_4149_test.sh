#!/usr/bin/env bash
# tests/lyu_vorlage_privat_4149_test.sh -- #4149: ein privater Helfer, den eine
# Vorlage nennt, war beim Verbraucher unter seinem Namen sichtbar und kollidierte.
# Er geht jetzt als "<Unit>_<Name>" in die .lyu.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$ROOT/tests/lib/fall_ziele.sh"
quelle kol a.lyx <<'LYX'
unit a;
fn hilf(x: int64): int64 { return x + 1; }
pub fn gen<T>(x: T): int64 { return hilf(x as int64); }
LYX
quelle kol b.lyx <<'LYX'
unit b;
fn hilf(x: int64, y: int64): int64 { return x * y; }
pub fn gen2<T>(x: T): int64 { return hilf(x as int64, 3); }
LYX
quelle kol m.lyx <<'LYX'
import std.io;
import a;
import b;
fn hilf(x: pchar): int64 { return 100; }
fn main(): int64 { PrintInt(gen<int64>(5)); PrintInt(gen2<int64>(5)); PrintInt(hilf("z"c)); return 0; }
LYX
fall kol 615100 "x86_64 arm64 riscv64" "quelle lyu"

# Gleiche Schreibweise, anderes Ding: Feld, Methode, Parameter, Local, Kommentar,
# Text. Dazu Klassenvorlage und der Helfer als Funktionswert.
quelle nah c.lyx <<'LYX'
unit c;
import std.io;
fn wert(): int64 { return 4; }
fn eins(x: int64): int64 { return x + 1; }
type S = struct { wert: int64; };
pub fn feld<T>(x: T): int64 {
  var s: S; s.wert := 2;            // wert() im Kommentar
  /* wert */ PrintStrLn("wert"c);
  return s.wert * 10 + wert();
}
pub fn par<T>(eins: T): int64 { return eins as int64; }
pub fn lok<T>(x: T): int64 { var wert: int64 := 7; return wert; }
pub fn zeiger<T>(x: T): int64 { var f := eins; return f(x as int64); }
pub type Box<T> = class { v: T; fn eins(): int64 { return 30; } fn g(): int64 { return self.eins() + wert(); } };
LYX
quelle nah m.lyx <<'LYX'
import std.io;
import c;
fn wert(): int64 { return 9; }
fn main(): int64 {
  PrintInt(feld<int64>(0)); PrintInt(par<int64>(5)); PrintInt(lok<int64>(0)); PrintInt(zeiger<int64>(1));
  var b: Box<int64> := new Box<int64>(); PrintInt(b.g()); PrintInt(wert());
  return 0;
}
LYX
fall nah $'wert\n24572349' "x86_64 arm64 riscv64" "quelle lyu"

# Von aussen ist der Helfer nicht rufbar -- schon sema lehnt ab.
mkdir -p "$TMP/aus"
bau --with-objcode --compile-unit "$TMP/kol/a.lyx" -o "$TMP/aus/a.lyu" || no "compile-unit a"
printf 'import a;\nfn main(): int64 { return hilf(1); }\n' > "$TMP/aus/m.lyx"
if (cd "$TMP/aus" && bau -I. m.lyx -o m); then no "hilf(1) von aussen angenommen"
elif grep -q "undefined function 'hilf'" "$TMP/log"; then echo "PASS aussen"
else no "falsche Meldung: $(grep -m2 -i error "$TMP/log")"; fi
ende
