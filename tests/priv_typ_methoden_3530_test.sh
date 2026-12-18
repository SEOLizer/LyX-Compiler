#!/usr/bin/env bash
# tests/priv_typ_methoden_3530_test.sh -- #3530: ein privater Typ MIT Methoden einer
# Unit (auch abgeleitet) kollidiert nicht mit dem gleichnamigen des Programms oder einer
# zweiten Unit. x86 meldete "Feld nicht aufloesbar", arm64/riscv64 banden still die
# Marke "Klasse_Methode" der anderen (105 statt 7008).
set -u
cd "$(dirname "$0")/.."
LYXC=${LYXC:-./lyxc}; LYXC=$(readlink -f "$LYXC"); ROOT=$PWD
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+ -- $2}"; FAIL=$((FAIL+1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000 2>/dev/null; ulimit -c 0 2>/dev/null
mkdir "$T/u" "$T/w" "$T/s"
cat > "$T/u/ut.lyx" <<'EOL'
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
cat > "$T/u/ut2.lyx" <<'EOL'
type Knoten = class { x: int64; fn Hole(): int64 { return self.x + 30; } };
pub fn Zwei(): int64 { var k: Knoten := new Knoten(); k.x := 3; return k.Hole(); }
EOL
cat > "$T/u/m.lyx" <<'EOL'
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
cat > "$T/w/ut.lyx" <<'EOL'
type Basis = class {
  w: int64;
  virtual fn Art(): int64 { return 1; }
  fn Hole(): int64 { return self.w + self.Art() * 100; }
};
type Kind = class extends Basis {
  z: int64;
  override fn Art(): int64 { return 2; }
  fn Zett(): int64 { return self.z + super.Art() * 10; }
};
pub fn Lauf(v: int64): int64 { var k: Kind := new Kind(); k.w := v; k.z := 3; var b: Basis := k; var t: int64 := 0; if (k is Kind) { t := 1; } return b.Hole() * 1000 + k.Zett() * 10 + t * 100000000; }
pub fn Name(): pchar { var b: Basis := new Kind(); return b.ClassName(); }
EOL
cat > "$T/w/m.lyx" <<'EOL'
import ut;
type Basis = class {
  a: int64;
  virtual fn Art(): int64 { return 7; }
  fn Hole(): int64 { return self.a + self.Art() * 1000; }
};
type Kind = class extends Basis {
  c: int64; d: int64;
  override fn Art(): int64 { return 8; }
  fn Zett(): int64 { return self.d; }
};
fn main(): int64 {
  var k: Kind := new Kind(); k.a := 5; k.d := 9;
  PrintLn(k.Hole()); PrintLn(k.Zett()); PrintLn(Lauf(7)); PrintLn(Name()); PrintLn(k.ClassName());
  return 0;
}
EOL
# statischer Aufruf am umbenannten Typ: nur x86 (der IR-Weg liefert fuer statische
# Methoden auch ohne Kollision 0, eigener Befund)
cat > "$T/s/ut.lyx" <<'EOL'
type K = class { x: int64; static fn Zahl(): int64 { return 4; } };
pub fn Statik(): int64 { return K.Zahl(); }
EOL
cat > "$T/s/m.lyx" <<'EOL'
import ut;
type K = class { y: int64; static fn Zahl(): int64 { return 9; } };
fn main(): int64 { PrintLn(Statik()); PrintLn(K.Zahl()); return 0; }
EOL
soll_u=$'7008\n207\n33\nKnoten\nKnoten'
soll_w=$'8005\n9\n100207130\nKind\nKind'
soll_s=$'4\n9'
for z in x86_64: arm64:${QEMU_ARM64:-fehlt} riscv64:${QEMU_RISCV64:-fehlt}; do
    ziel=${z%:*}; q=${z#*:}
    [ -z "$q" ] && [ "$(uname -m)" != x86_64 ] && continue
    [ -n "$q" ] && { command -v $q >/dev/null || { echo "SKIP $ziel: $q fehlt"; continue; }; }
    opt=; [ -n "$q" ] && opt=--target=$ziel
    for f in u w s; do
        [ $f = s ] && [ -n "$q" ] && continue
        (cd "$T/$f" && "$LYXC" --std-path="$ROOT" -I . $opt m.lyx -o m.$ziel) > "$T/log" 2>&1 || { nok "$ziel $f Bau" "$(grep -i error "$T/log")"; continue; }
        aus="$($q "$T/$f/m.$ziel" 2>&1)"; s=soll_$f
        [ "$aus" = "${!s}" ] && ok "$ziel $f" || nok "$ziel $f" "'$aus'"
    done
done
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" = 0 ]
