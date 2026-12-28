#!/usr/bin/env bash
# tests/feld_klasse_klammern_4139_test.sh -- #4139: ein Feld mit Klassen- oder
# Struct-Typ, mit Klammern aufgerufen, muss beim Uebersetzen scheitern (vorher
# rc=0 und SIGSEGV). Luecke in #2429: lokal, `new` ohne Typangabe, `self`,
# Alias, geerbt, importiert (Quelle und .lyu).
# Gegenseite: Methode gleichen Namens und Funktionszeiger-Felder bleiben gueltig.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
cd "$TMP" || exit 1
mkdir imp lyu

cat > imp/ui.lyx <<'LYX'
unit ui;
pub type TBuf = class { n: int64; }
pub type TBase = class { Text: TBuf; }
pub type TEdit = class extends TBase { cb: fn(): int64; z: int64; }
pub type TOther = class { fn Text(): int64 { return 5; } }
LYX

# nein <name> <weitere Schalter> <Feld> ; Quelle in x.lyx
nein() {
  if "$LYXC" x.lyx --std-path="$ROOT" $2 -o x >log 2>&1; then fail "$1: angenommen"
  elif ! grep -q "'$3' ist ein Feld von" log; then fail "$1: $(grep -m2 -i error log)"; fi
}

K='type TBuf = class { n: int64; } type TAl = TBuf; type TS = struct { n: int64; }
type TEdit = class { Text: TBuf; a: TAl; s: TS; }'
for f in Text a s; do
  printf 'unit main;\n%s\nfn main(): int64 { var e: TEdit := new TEdit(); e.%s(); return 0; }\n' "$K" $f > x.lyx
  nein "lokal $f" "" $f
done
printf 'unit main;\n%s\nfn main(): int64 { var e := new TEdit(); e.Text(); return 0; }\n' "$K" > x.lyx
nein "new ohne Typangabe" "" Text
printf 'unit main;\ntype TBuf = class { n: int64; }\ntype TEdit = class { Text: TBuf; fn u(): int64 { self.Text(); return 0; } }\nfn main(): int64 { return 0; }\n' > x.lyx
nein "self" "" Text
printf 'unit main;\n%s\ntype TK = class extends TEdit { z: int64; }\nfn main(): int64 { var k: TK := new TK(); k.Text(); return 0; }\n' "$K" > x.lyx
nein "geerbt" "" Text

# Empfaenger ist selbst Feld oder Aufrufergebnis; Basisklasse importiert.
H="$K
type H = class { edit: TEdit; fn u(): int64 { self.edit.Text(); return 0; } }
fn mk(): TEdit { return new TEdit(); }"
printf 'unit main;\n%s\nfn main(): int64 { return 0; }\n' "$H" > x.lyx
nein "self.feld" "" Text
H="$K
type H = class { edit: TEdit; }
fn mk(): TEdit { return new TEdit(); }"
for r in 'h.edit' 'mk()'; do
  printf 'unit main;\n%s\nfn main(): int64 { var h: H := new H(); %s.Text(); return 0; }\n' "$H" "$r" > x.lyx
  nein "Empfaenger $r" "" Text
done
for weg in "-I imp"; do
  printf 'unit main;\nimport ui;\ntype TMy = class extends TEdit { q: int64; }\nfn main(): int64 { var k: TMy := new TMy(); k.Text(); return 0; }\n' > x.lyx
  nein "lokale Ableitung importierter Klasse" "$weg" Text
  printf 'unit main;\nimport ui;\ntype TMy = class extends TEdit { fn u(): int64 { self.Text(); return 0; } }\nfn main(): int64 { return 0; }\n' > x.lyx
  nein "self in lokaler Ableitung" "$weg" Text
done

"$LYXC" --std-path="$ROOT" --compile-unit imp/ui.lyx -o lyu/ui.lyu >log 2>&1 || fail "ui.lyu: $(grep -m2 -i error log)"
printf 'unit k;\nimport ui;\npub type TSub = class { e: TEdit; }\n' > imp/k.lyx
printf 'unit main;\nimport ui;\nimport k;\nfn main(): int64 { var s: TSub := new TSub(); s.e.Text(); return 0; }\n' > x.lyx
nein "Kette ueber importierte Klasse" "-I imp" Text

for weg in imp lyu; do
  printf 'unit main;\nimport ui;\nfn main(): int64 { var e: TEdit := new TEdit(); e.Text(); return 0; }\n' > x.lyx
  nein "$weg geerbt" "-I $weg" Text
  printf 'unit main;\nimport ui;\ntype TS = class { e: TEdit; }\nfn main(): int64 { var s: TS := new TS(); s.e := new TEdit(); s.e.Text(); return 0; }\n' > x.lyx
  nein "$weg Feld einer lokalen Klasse" "-I $weg" Text
  printf 'unit main;\nimport ui;\nfn main(): int64 { var e: TEdit := new TEdit(); e.z(); return 0; }\n' > x.lyx
  nein "$weg int64" "-I $weg" z
done

cat > x.lyx <<'LYX'
unit main;
import ui;
type F = fn(): int64;
type G = F;
fn w(): int64 { return 9; }
type T = class { a: F; b: G; fn u(): int64 { return self.a() + self.b(); } }
fn main(): int64 {
  var t: T := new T(); t.a := w; t.b := w;
  var o: TOther := new TOther();
  var e := new TEdit(); e.cb := w;
  PrintInt(t.u() + t.a() + t.b() + o.Text() + e.cb()); PrintLn("");
  return 0;
}
LYX
"$LYXC" x.lyx --std-path="$ROOT" -I imp -o y >log 2>&1 || fail "gueltige Aufrufe abgewiesen: $(grep -m2 -i error log)"
ist="$(ulimit -c 0; timeout 20 ./y 2>&1)"
[ "$ist" = 50 ] || fail "gueltige Aufrufe: '$ist' statt 50"

[ $FAIL = 0 ] && echo "PASS feld_klasse_klammern_4139"
exit $FAIL
