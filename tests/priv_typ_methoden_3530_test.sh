#!/usr/bin/env bash
# tests/priv_typ_methoden_3530_test.sh -- #3530: ein privater Typ MIT Methoden einer
# Unit kollidiert nicht mit dem gleichnamigen des Programms oder einer zweiten Unit
# (x86 meldete "Feld nicht aufloesbar"). Nur x86-64: der IR-Weg bildet die Marke
# "Klasse_Methode" noch ohne Unit und ist ein eigener offener Rest.
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}; LYXC=$(readlink -f "$LYXC"); ROOT=$PWD
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
[ "$(uname -m)" = x86_64 ] || { echo "SKIP: nur x86-64"; exit 0; }
cat > "$T/ut.lyx" <<'EOL'
type Knoten = class {
  w: int64;
  virtual fn Art(): int64 { return 1; }
  fn Hole(): int64 { var q: Knoten := self; return q.w + self.Art() * 100; }
};
type Kind = class extends Knoten {
  override fn Art(): int64 { return 2; }
};
var g: Knoten;
pub fn Lauf(v: int64): int64 { var k: Knoten := new Kind(); k.w := v; g := k; return g.Hole(); }
pub fn Name(): pchar { var k: Knoten := new Knoten(); return k.ClassName(); }
EOL
cat > "$T/ut2.lyx" <<'EOL'
type Knoten = class { x: int64; fn Hole(): int64 { return self.x + 30; } };
pub fn Zwei(): int64 { var k: Knoten := new Knoten(); k.x := 3; return k.Hole(); }
EOL
cat > "$T/m.lyx" <<'EOL'
import ut;
import ut2;
type Knoten = class {
  a: int64; b: int64;
  virtual fn Art(): int64 { return 7; }
  fn Hole(): int64 { return self.a + self.b + self.Art() * 1000; }
};
fn main(): int64 {
  var k: Knoten := new Knoten(); k.a := 5; k.b := 3;
  PrintLn(k.Hole()); PrintLn(Lauf(7)); PrintLn(Zwei()); PrintLn(Name()); PrintLn(k.ClassName());
  return 0;
}
EOL
soll=$'7008\n207\n33\nKnoten\nKnoten'
(cd "$T" && "$LYXC" --std-path="$ROOT" -I . m.lyx -o m) > "$T/log" 2>&1 || { echo "FAIL Bau -- $(grep -i error "$T/log")"; exit 1; }
aus="$("$T/m" 2>&1)"
[ "$aus" = "$soll" ] && { echo "PASS x86_64: Methoden, VMT, ClassName je eigener Knoten"; exit 0; }
echo "FAIL x86_64 -- '$aus'"; exit 1
