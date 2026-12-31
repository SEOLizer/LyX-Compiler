#!/usr/bin/env bash
# #4161: Rechnung mit einem aus einer DRITTEN Unit geerbten Feld: auf dem IR-Weg
# war der Ausdruckstyp unbestimmbar (PrintLn brach ab).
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

cat > "$T/ubase.lyx" <<'LYX'
pub type TBase = class {
  Tag: int64;
  F: f64;
  Klein: int8;
  G: f32;
  S: pchar;
  U: uint16;
  fn Setz() { self.Klein := -3; self.G := 2.5; self.U := 65535; }
  fn Zeig() { PrintLn(self.Klein); PrintLn(self.G + 0.0); PrintLn(self.U); }
};
LYX
cat > "$T/umid.lyx" <<'LYX'
import ubase;
pub type TDer = class extends TBase {
  X: int64;
};
pub type TBar = class {
  fn Add(): TDer {
    var d: TDer := new TDer();
    d.Tag := 7; d.F := 1.5; d.Klein := -3; d.G := 2.5; d.S := "hallo"c; d.X := 9;
    return d;
  }
};
LYX
cat > "$T/q.lyx" <<'LYX'
import umid;

type TLok = class extends TDer {
  Y: int64;
};

fn main(): int64 {
  var bar: TBar := new TBar();
  var d: TDer := bar.Add();
  var n: int64 := 1;
  PrintLn(d.Tag - n);
  PrintLn(d.Tag + 1);
  PrintLn(d.F + 1.0);
  PrintLn(d.F * d.F);
  PrintLn(d.Klein + 0);
  PrintLn(d.G + 1.0);
  PrintLn(d.S);
  var l: TLok := new TLok();
  l.Tag := 20; l.F := 3.5;
  PrintLn(l.Tag - n);
  PrintLn(l.F + 1.0);
  // schmale Felder: Basis schreibt, Ableitung liest und umgekehrt
  d.Setz();
  PrintLn(d.Klein); PrintLn(d.G + 0.0); PrintLn(d.U);
  d.Klein := -5; d.G := 1.25; d.U := 40000; d.Zeig();
  l.Setz();
  PrintLn(l.Klein); PrintLn(l.G + 0.0); PrintLn(l.U);
  l.Klein := -7; l.G := 4.5; l.U := 7; l.Zeig();
  return 0;
}
LYX
SOLL=$(printf '6\n8\n2.500000\n2.250000\n-3\n3.500000\nhallo\n19\n4.500000\n-3\n2.500000\n65535\n-5\n1.250000\n40000\n-3\n2.500000\n65535\n-7\n4.500000\n7')

lauf() {   # $1 Ziel, $2 Emulator
  if ! (cd "$T" && "$LYXC" q.lyx -I . --std-path="$REPO" --target="$1" -o "q_$1" > "$1.log" 2>&1); then
    bad "$1 uebersetzt"; grep -v '^ ' "$T/$1.log" | head -5; return
  fi
  local out; out=$( ulimit -c 0; ${2:-} "$T/q_$1" 2>&1 )
  [ "$out" = "$SOLL" ] && ok "$1" || bad "$1: '$out'"
}
lauf x86_64
[ -n "$QEMU_ARM64" ] && lauf arm64 "$QEMU_ARM64" || echo "SKIP arm64"
[ -n "$QEMU_RISCV64" ] && lauf riscv64 "$QEMU_RISCV64" || echo "SKIP riscv64"
# lyxos laeuft hier nicht (Kernel noetig): nur die Uebersetzung.
(cd "$T" && "$LYXC" q.lyx -I . --std-path="$REPO" --target=lyxos -o q_lyxos > lyxos.log 2>&1) \
  && ok "lyxos uebersetzt" || bad "lyxos uebersetzt"
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
