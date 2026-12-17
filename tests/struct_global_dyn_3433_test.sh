#!/usr/bin/env bash
# tests/struct_global_dyn_3433_test.sh — #3433 (Rest von #3421), Punkt 2 und 3.
#
#   Punkt 2: push/pop/Index/Feldzuweisung auf ein GLOBALES dynamisches Array
#            (`var g: S[] := [];`) waren auf x86 falsch: die Globale kannte ihre
#            Array-Art nur ohne Startwert, `:= []` lief am Array vorbei -- push
#            schrieb ins Leere (len 0 still), `g[0].a` brach mit #2131 ab oder
#            stuerzte ab. Der Elementtyp fehlte ausserdem (Schrittweite 8).
#   Punkt 3: Struct-Elemente ueber 8 KiB (1100 Ganzzahlen) auf leer angelegten
#            Arrays. Gemessen funktionierte das schon; der Test haelt es fest.
#
# GEMESSEN WIRD DIE AUSGABE, nicht die Uebersetzung. Erwartung je Ziel gleich.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/qemu.sh"   # #2048: Emulatorname nur dort suchen
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0 2>/dev/null
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# Quelle 1: Globale mit `:= []`, Struct 16 Byte, Struct 8 Byte, int64; Push, Index, Feldzuweisung, Pop.
cat > "$TMP/a.lyx" <<'LYX'
import std.io;
type S16 = struct { a: int64; b: int64; };
type S8 = struct { a: int64; };
var gp: S16[] := [];
var g8: S8[] := [];
var gi: int64[] := [];
fn main(): int64 {
  var x: S16; x.a := 1; x.b := 2;
  push(gp, x); x.a := 3; x.b := 4; push(gp, x);
  var s5: S8; s5.a := 5; push(g8, s5); s5.a := 6; push(g8, s5);
  push(gi, 40); push(gi, 50);
  PrintLn(IntToStr(len(gp))); PrintLn(IntToStr(len(g8))); PrintLn(IntToStr(len(gi)));
  PrintLn(IntToStr(gp[0].a)); PrintLn(IntToStr(gp[0].b)); PrintLn(IntToStr(gp[1].a)); PrintLn(IntToStr(gp[1].b));
  gp[1].b := 44;
  PrintLn(IntToStr(gp[1].b));
  var y: S16; y.a := 9; y.b := 10;
  gp[0] := y;
  PrintLn(IntToStr(gp[0].a)); PrintLn(IntToStr(gp[0].b));
  var p: S16 := pop(gp);
  PrintLn(IntToStr(p.a)); PrintLn(IntToStr(p.b)); PrintLn(IntToStr(len(gp)));
  var q: S8 := pop(g8);
  PrintLn(IntToStr(q.a));
  var r: int64 := pop(gi);
  PrintLn(IntToStr(r));
  return 0;
}
LYX
EXP_A="2
2
2
1
2
3
4
44
9
10
3
44
1
6
50"

# Quelle 2: Globale OHNE Startwert (der Bestandsfall) und ein 8-Byte-Struct
# mit Methode-freiem Zugriff ueber den Index.
cat > "$TMP/b.lyx" <<'LYX'
import std.io;
type S8 = struct { a: int64; };
var gs: S8[];
fn main(): int64 {
  var x: S8; x.a := 7;
  push(gs, x); x.a := 9; push(gs, x);
  PrintLn(IntToStr(len(gs)));
  PrintLn(IntToStr(gs[0].a));
  PrintLn(IntToStr(gs[1].a));
  var q: S8 := pop(gs);
  PrintLn(IntToStr(q.a));
  return 0;
}
LYX
EXP_B="2
7
9
9"

# Quelle 3: Struct ueber 8 KiB, lokal und global, mit Schreiben und Lesen je Element.
cat > "$TMP/c.lyx" <<'LYX'
import std.io;
type Big = struct { a: [1100]int64; };
var gb: Big[];
fn main(): int64 {
  var arr: Big[];
  var b: Big; b.a[0] := 5; push(arr, b); b.a[0] := 6; push(arr, b); b.a[0] := 7; push(arr, b);
  PrintLn(IntToStr(len(arr)));
  PrintLn(IntToStr(arr[1].a[0]));
  arr[0].a[0] := 8; PrintLn(IntToStr(arr[0].a[0]));
  var c: Big := pop(arr); PrintLn(IntToStr(c.a[0]));
  var g: Big; g.a[0] := 11; push(gb, g);
  PrintLn(IntToStr(len(gb)));
  PrintLn(IntToStr(gb[0].a[0]));
  return 0;
}
LYX
EXP_C="3
6
8
7
1
11"

# Fall: Quelle, erwartete Ausgabe, Name.
fall() {
  local q="$1" erw="$2" name="$3" t run out
  for t in x86_64 arm64 riscv64; do
    case $t in arm64) run="$QEMU_ARM64";; riscv64) run="$QEMU_RISCV64";; *) run="";; esac
    if [ "$t" != x86_64 ] && [ -z "$run" ]; then echo "SKIP $name $t: kein Emulator (lib/qemu.sh)"; continue; fi
    if ! "$LYXC" --target=$t --std-path="$ROOT" "$q" -o "$TMP/bin_${name}_$t" >"$TMP/log_${name}_$t" 2>&1; then
      no "$name $t: uebersetzt" "$(grep -iE 'error|lyxc:' "$TMP/log_${name}_$t" | head -1)"; continue
    fi
    out="$( ( cd "$TMP"; if [ -n "$run" ]; then timeout 60 $run "$TMP/bin_${name}_$t"; else timeout 60 "$TMP/bin_${name}_$t"; fi ) 2>&1 )"; rc=$?
    if [ "$rc" -ge 128 ]; then no "$name $t" "Absturz rc=$rc"; continue; fi
    if [ "$out" = "$erw" ]; then ok "$name $t"; else no "$name $t" "Ausgabe '$(echo $out)' erwartet '$(echo $erw)'"; fi
  done
}

fall "$TMP/a.lyx" "$EXP_A" "3433-global-mit-leer-init"
fall "$TMP/b.lyx" "$EXP_B" "3433-global-ohne-init"
fall "$TMP/c.lyx" "$EXP_C" "3433-gross-struct"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
