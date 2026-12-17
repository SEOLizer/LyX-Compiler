#!/usr/bin/env bash
# tests/struct_inline_feld_3382_test.sh -- Struct MIT Methode als FELD eines Structs (#3382).
#
# Ursache: der Struct-Vorlauf (cg_prebuildStructLayouts) vermass das aeussere
# Struct, bevor das innere (Typ mit Methode = Klassenlayout, entsteht erst im
# Klassen-Vorlauf) ein Layout hatte. cg_typeIstInlineStruct fand die Klasse
# nicht und legte das Feld als ZEIGER ab; `o.i.a := 7` schrieb durch eine Null
# (SIGSEGV, rc 139). Der IR-Weg legt es inline ab. Dazu hatte
# cg_typeIstInlineStruct noch die VMTOFF-Pruefung, die #3219 in
# cg_typeIstWertStruct schon abgebaut hatte.
#
# Geprueft wird die WIRKUNG: derselbe Wert auf x86, arm64 und riscv64; beide
# Seiten (inneres Struct mit und ohne Methode), beide Deklarationsreihenfolgen,
# Nachbarfelder bleiben unberuehrt, ein Zwei-Ebenen-Fall.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

ZIELE="x86"
[ -n "$QEMU_ARM64" ] && ZIELE="$ZIELE arm64" || echo "HINWEIS: Emulator fuer arm64 fehlt"
[ -n "$QEMU_RISCV64" ] && ZIELE="$ZIELE riscv" || echo "HINWEIS: Emulator fuer riscv fehlt"

fall() { # name erwartet  (Quelle auf stdin)
  local name="$1" erw="$2" z
  cat > "$TMP/$name.lyx"
  for z in $ZIELE; do
    local opt="" q=""
    [ "$z" = arm64 ] && { opt="--target=arm64"; q="$QEMU_ARM64"; }
    [ "$z" = riscv ] && { opt="--target=riscv"; q="$QEMU_RISCV64"; }
    if ! (cd "$ROOT" && timeout 200 "$LYXC" --std-path="$ROOT" $opt "$TMP/$name.lyx" -o "$TMP/$name.$z" >"$TMP/$name.$z.log" 2>&1); then
      no "$name $z" "uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/$name.$z.log")"; continue
    fi
    local got
    got=$( cd "$TMP" && timeout 60 $q "$TMP/$name.$z" 2>&1 | tr '\n' ' ' ); got="${got% }"
    if [ "$got" = "$erw" ]; then ok "$name $z: $got"; else no "$name $z" "'$got' erwartet '$erw'"; fi
  done
}

fall mit_methode '7 7 3 1' <<'LYX'
type Inner = struct { a: int64; fn getA(): int64 { return self.a; } };
type Outer = struct { x: int64; i: Inner; y: int64; };
fn main(): int64 {
  var o: Outer;
  o.x := 1; o.i.a := 7; o.y := 3;
  PrintLn(StrFromInt(o.i.a));
  PrintLn(StrFromInt(o.i.getA()));
  PrintLn(StrFromInt(o.y));
  PrintLn(StrFromInt(o.x));
  return 0;
}
LYX
fall ohne_methode '7 3 1' <<'LYX'
type Inner = struct { a: int64; };
type Outer = struct { x: int64; i: Inner; y: int64; };
fn main(): int64 {
  var o: Outer;
  o.x := 1; o.i.a := 7; o.y := 3;
  PrintLn(StrFromInt(o.i.a));
  PrintLn(StrFromInt(o.y));
  PrintLn(StrFromInt(o.x));
  return 0;
}
LYX
fall aeusseres_vor_innerem '7 3 1' <<'LYX'
type Outer = struct { x: int64; i: Inner; y: int64; };
type Inner = struct { a: int64; fn getA(): int64 { return self.a; } };
fn main(): int64 {
  var o: Outer;
  o.x := 1; o.i.a := 7; o.y := 3;
  PrintLn(StrFromInt(o.i.getA()));
  PrintLn(StrFromInt(o.y));
  PrintLn(StrFromInt(o.x));
  return 0;
}
LYX
fall zwei_ebenen '5 9 2' <<'LYX'
type A = struct { v: int64; fn get(): int64 { return self.v; } };
type B = struct { a: A; k: int64; };
type C = struct { b: B; z: int64; };
fn main(): int64 {
  var c: C;
  c.b.a.v := 5; c.b.k := 9; c.z := 2;
  PrintLn(StrFromInt(c.b.a.get()));
  PrintLn(StrFromInt(c.b.k));
  PrintLn(StrFromInt(c.z));
  return 0;
}
LYX
fall kopie_teilt_nicht '7 8' <<'LYX'
type Inner = struct { a: int64; fn getA(): int64 { return self.a; } };
type Outer = struct { x: int64; i: Inner; };
fn main(): int64 {
  var o: Outer;
  o.i.a := 7;
  var p: Outer := o;
  p.i.a := 8;
  PrintLn(StrFromInt(o.i.a));
  PrintLn(StrFromInt(p.i.a));
  return 0;
}
LYX
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
