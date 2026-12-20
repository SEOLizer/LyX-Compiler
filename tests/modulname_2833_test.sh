#!/usr/bin/env bash
# #2833: qualifizierte Namen `Modul::Name`. Gemessen wird der WERT des
# Erzeugnisses; jede Ablehnung an ihrer Meldung.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
export LYXC
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cat > "$TMP/geo.lyx" <<'E'
unit geo;
pub con K: int64 := 7;
pub enum Farbe { Rot, Gruen }
pub type P = struct { x: int64; };
pub fn zwei(): int64 { return 2; }
fn privat(): int64 { return 9; }
E
printf 'unit geo2;\npub fn zwei(): int64 { return 20; }\n' > "$TMP/geo2.lyx"
printf 'unit boese;\nimport geo;\npub fn f(): int64 { return geo::privat(); }\n' > "$TMP/boese.lyx"
printf 'unit mitte;\nimport geo;\npub fn doppelt(): int64 { return geo::zwei() * geo::K; }\n' > "$TMP/mitte.lyx"

lauf() { # name, erwarteter rc, Ziel, Quelltext
  local q="$TMP/$1.lyx" e="$TMP/$1.bin" run="" rc
  printf '%b' "$4" > "$q"
  case "$3" in
    x86_64) "$LYXC" "$q" -o "$e" --std-path="$ROOT" -I "$TMP" >"$TMP/log" 2>&1 ;;
    *) run="qemu-${3/arm64/aarch64}"; run="${run/riscv/riscv64}"
       command -v "$run" >/dev/null || { echo "SKIP $1 ($3: $run fehlt)"; return; }
       "$LYXC" "$q" --target="$3" -o "$e" --std-path="$ROOT" -I "$TMP" >"$TMP/log" 2>&1 ;;
  esac
  if [ ! -x "$e" ]; then echo "FAIL $1: uebersetzt nicht: $(tail -n3 "$TMP/log")"; FAIL=1; return; fi
  $run "$e" >/dev/null 2>&1; rc=$?
  if [ $rc = "$2" ]; then echo "PASS $1"; else echo "FAIL $1: rc=$rc statt $2"; FAIL=1; fi
}
weist() { # name, Meldung, Quelltext
  printf '%b' "$3" > "$TMP/$1.lyx"
  "$LYXC" "$TMP/$1.lyx" -o "$TMP/$1.bin" --std-path="$ROOT" -I "$TMP" >"$TMP/log" 2>&1
  if [ ! -e "$TMP/$1.bin" ] && grep -q "$2" "$TMP/log"; then echo "PASS $1"
  else echo "FAIL $1: $(grep -i error "$TMP/log" | head -n2)"; FAIL=1; fi
}

ALLES='import geo;
fn id(p: geo::P): int64 { return p.x; }
fn main(): int64 {
  var p: geo::P; p.x := 1;
  var f: geo::Farbe := geo::Farbe.Gruen;
  var t: int64 := 0;
  match f { case geo::Farbe.Gruen => { t := 100; } case _ => { t := 50; } }
  return geo::zwei() * 10 + geo::K + id(p) + f + t;
}
'
for z in x86_64 arm64 riscv; do lauf "modulname.gueltig.$z" 129 $z "$ALLES"; done
lauf modulname.alias 223 x86_64 'import geo as g;\nimport geo2;\nfn main(): int64 { var p: g::P; p.x := 3; return g::zwei()*100 + geo2::zwei() + p.x; }\n'
lauf modulname.voller-pfad 11 x86_64 'import std.math;\nfn main(): int64 { return math::Abs64(0-5) + std::math::Abs64(0-6); }\n'
lauf modulname.in-unit 14 x86_64 'import mitte;\nfn main(): int64 { return mitte::doppelt(); }\n'
lauf modulname.lokaler-name-wie-modul 9 x86_64 'import geo;\nfn main(): int64 { var geo: int64 := 7; return geo + geo::zwei(); }\n'

lauf modulname.allow-davor 2 x86_64 'import geo;\n@allow(W001)\nfn main(): int64 { return geo::zwei(); }\n'
printf 'unit glob;\npub var g: int64 := 1;\npub type C = class { a: int64; fn Init() { self.a := 4; } };\n' > "$TMP/glob.lyx"
lauf modulname.zuweisung-new 14 x86_64 'import glob;\nfn main(): int64 { glob::g := 10; var c: glob::C := new glob::C(); c.Init(); return glob::g + c.a; }\n'
weist modulname.allow-nicht-pub "line 3): Modul 'geo' exportiert kein 'privat'" 'import geo;\n@allow(W001)\nfn main(): int64 { return geo::privat(); }\n'
weist modulname.verdeckt-methode "deklariert selbst den Namen" 'import geo;\ntype A = class { fn zwei(): int64 { return 1; } };\nfn main(): int64 { return geo::zwei(); }\n'
weist modulname.verdeckt-andere-funktion "deklariert selbst den Namen" 'import geo;\nfn f() { var K: int64 := 1; }\nfn main(): int64 { return geo::K; }\n'
printf 'unit gg;\npub type Box<T> = class { v: T; fn Init() { self.v := 3 as T; } };\npub fn id<T>(x: T): T { return x; }\n' > "$TMP/gg.lyx"
lauf modulname.generisch 7 x86_64 'import gg;\nfn main(): int64 { var b: gg::Box<int64> := new gg::Box<int64>(); b.Init(); return b.v + gg::id<int64>(4); }\n'
# FA-4/FA-10: nur die Exportpruefung faengt den Namen eines FREMDEN Moduls
weist modulname.fremdes-modul "exportiert kein 'doppelt'" 'import geo;\nimport mitte;\nfn main(): int64 { return geo::doppelt(); }\n'
weist modulname.nicht-pub "exportiert kein 'privat'" 'import geo;\nfn main(): int64 { return geo::privat(); }\n'
weist modulname.unbekanntes-symbol "exportiert kein 'nix'" 'import geo;\nfn main(): int64 { return geo::nix; }\n'
weist modulname.unbekanntes-modul "kein importiertes Modul" 'fn main(): int64 { return geo::K; }\n'
weist modulname.enum-mit-doppelpunkt "Enum.Variante" 'enum E { A, B }\nfn main(): int64 { return E::B; }\n'
weist modulname.verdeckt "deklariert selbst den Namen" 'import geo;\nfn main(): int64 { var K: int64 := 1; return geo::K; }\n'
weist modulname.verdeckt-parameter "deklariert selbst den Namen" 'import geo;\nfn f(a: int64, K: int64): int64 { return geo::K; }\nfn main(): int64 { return f(1, 2); }\n'
weist modulname.nur-alias "nur Alias::Name" 'import geo as g;\nfn main(): int64 { return geo::zwei(); }\n'
weist modulname.mehrdeutig "mehrdeutiger Modulname" 'import geo;\nimport std.math as m;\nimport geo2 as geo;\nfn main(): int64 { return geo::zwei(); }\n'
weist modulname.zwei-exporteure "mehrdeutiges Symbol 'zwei'" 'import geo;\nimport geo2;\nfn main(): int64 { return geo::zwei(); }\n'
weist modulname.in-unit-nicht-pub "exportiert kein 'privat'" 'import boese;\nfn main(): int64 { return 0; }\n'
exit $FAIL
