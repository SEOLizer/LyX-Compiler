#!/usr/bin/env bash
# #4165: property ueber eine Modulvariable in einer IMPORTIERTEN Unit brach mit
# "Typ des Empfaengers nicht bestimmbar" ab. Gleichnamige Variablen zweier Units
# mit verschiedenen Klassen (g) muessen getrennt bleiben -- TOther.FW liegt an
# einem anderen Versatz.
set -u
cd "$(dirname "$0")/.." || exit 1
LYXC=${LYXC:-./lyxc}; case "$LYXC" in /*) ;; *) LYXC="$PWD/${LYXC#./}" ;; esac
_g="$(dirname "$0")/lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
REPO=$(pwd)
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAIL=0; PASS=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$T/u.lyx" <<'LYX'
unit u;
pub type TBox = class {
  FW: int64;
  Gs: int64;
  property W: int64 read FW write FW;
  fn GetH(): int64 { return self.Gs + 1; }
  fn SetH(value: int64) { self.Gs := value * 2; }
  property H: int64 read GetH write SetH;
};
pub type TOther = class {
  FW: int64;
  Anders: int64;
  property W: int64 read Anders write Anders;
};
pub type THol = class { Kind: TBox; fn Hol(): TBox { return self.Kind; } };
LYX
cat > "$T/s2.lyx" <<'LYX'
unit s2;
import u;
var g: TOther;
pub fn zwei(): void { g := new TOther(); g.W := 40; PrintInt(g.W); PrintInt(g.Anders); PrintInt(g.FW); PrintStr("\n"c); }
LYX
cat > "$T/s.lyx" <<'LYX'
unit s;
import u;
type TEig = class { FE: int64; property E: int64 read FE write FE; };
type TEh = class { Kind: TEig; fn Hol(): TEig { return self.Kind; } };
var k: THol;
var e: TEh;
var arr: array<TBox>;
pub fn kette(): void {
  k := new THol(); k.Kind := new TBox(); k.Kind.W := 3; PrintInt(k.Kind.W); k.Hol().W := 4; PrintInt(k.Hol().W);
  e := new TEh(); e.Kind := new TEig(); e.Kind.E := 5; PrintInt(e.Kind.E); e.Hol().E := 6; PrintInt(e.Hol().E);
  push(arr, new TBox()); arr[0].W := 7; PrintInt(arr[0].W); PrintStr("\n"c);
}
pub var p: TBox;
var g: TBox;
var h := new TBox();
pub fn set(): void {
  g := new TBox(); g.W := 3; PrintInt(g.W); g.W += 2; PrintInt(g.W); g.H := 5; PrintInt(g.H);
  p := new TBox(); p.W := 8; PrintInt(p.W);
  h := new TBox(); h.W := 6; PrintInt(h.W); PrintStr("\n"c);
}
LYX
cat > "$T/m.lyx" <<'LYX'
import s2;
import s;
fn main(): int64 { set(); zwei(); p.W := 9; PrintInt(p.W); PrintStr("\n"c); kette(); return 0; }
LYX
# andere Importreihenfolge: gleichnamiges `g` darf nicht die Klasse tauschen
sed '1{h;d};2{G}' "$T/m.lyx" > "$T/m2.lyx"
SOLL=$(printf '3511''86\n40400\n9\n34567')

lauf() {   # $1 Ziel, $2 Emulator (leer = direkt), $3 Hauptdatei
  if ! (cd "$T" && "$LYXC" "${3:-m}.lyx" -I . --std-path="$REPO" --target="$1" -o "m_$1" > "$1.log" 2>&1); then
    bad "$1 uebersetzt"; grep error "$T/$1.log" | head -5; return
  fi
  local out; out=$( ulimit -c 0; ${2:-} "$T/m_$1" 2>&1 )
  [ "$out" = "$SOLL" ] && ok "$1" || bad "$1: '$out' statt '$SOLL'"
}
lauf x86_64
lauf x86_64 "" m2
[ -n "$QEMU_ARM64" ] && lauf arm64 "$QEMU_ARM64" || echo "SKIP arm64"
[ -n "$QEMU_RISCV64" ] && lauf riscv64 "$QEMU_RISCV64" || echo "SKIP riscv64"
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
