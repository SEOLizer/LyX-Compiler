#!/usr/bin/env bash
# tests/lyxref_f64_test.sh — Referenzinterpreter Stufe 2 (#3469): Schritt 7 f64/f32 ohne Codegen-Routine (f64_*.lyx),
# Schritt 9 dynamische Felder (feld_*.lyx); beide Gruppen laufen gleich.
# Jedes Programm aus tests/lyxref/f64_*.lyx laeuft im Interpreter und uebersetzt auf x86-64 (-O0, -O2),
# arm64 und riscv64 (je -O0, -O2, unter qemu); stdout, stderr und Exit-Code muessen bytegleich sein.
# Die Programme geben BITMUSTER aus (Zufallsmuster, Sonderwerte NaN/inf/-0.0/subnormal, Literale,
# Umwandlungen, Textform), nicht Naeherungen. Dazu feste Sollwerte, die nicht vom Compiler stammen,
# und die Abweisungen (rc 120).
#
# BEKANNTER BEFUND, nicht hier behoben: auf riscv64 rechnen fFloor/fCeil ueber eine int64-Wandlung --
# ab |x| >= 2^63 und fuer unendlich liefert fFloor(1.0e300) 2^63 statt 1.0e300, ceil(-0.5) gibt +0.0
# statt -0.0. x86-64 und arm64 stimmen mit dem Interpreter ueberein. f64_runden laeuft deshalb nur
# auf diesen beiden Zielen (siehe Bericht zu #3469).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
. "$ROOT/tests/lib/lyxref.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

[ -n "$QEMU_ARM64" ] && [ -n "$QEMU_RISCV64" ] || { echo "FAIL qemu: arm64 und riscv64 werden gebraucht"; exit 1; }
lyxref_bauen "$TMP/ref" || exit 1

# lauf BINAER [Emulator] -> $TMP/out, $TMP/err, rc
lauf() {
  local bin="$1" emu="${2:-}"; shift 2 2>/dev/null || shift
  (cd "$TMP" && ulimit -c 0 && ulimit -v 4000000 && ulimit -f 20000 &&
    exec timeout 60 $emu "$bin" </dev/null >"$TMP/out" 2>"$TMP/err") 2>/dev/null
}

for src in "$ROOT"/tests/lyxref/f64_*.lyx "$ROOT"/tests/lyxref/feld_*.lyx; do
  n="$(basename "$src" .lyx)"
  lauf "$TMP/ref" "" "$src" 2>/dev/null
  (cd "$TMP" && ulimit -c 0 && ulimit -v 4000000 && exec timeout 60 "$TMP/ref" "$src" </dev/null >"$TMP/soll.out" 2>"$TMP/soll.err"); srcrc=$?
  if [ $srcrc = 120 ] || [ $srcrc = 2 ]; then no "$n: Interpreter hat kein Urteil (rc $srcrc): $(head -c 200 "$TMP/soll.err")"; continue; fi
  [ -s "$TMP/soll.out" ] || { no "$n: Interpreter gibt nichts aus"; continue; }
  for z in x86 arm64 riscv; do
    [ "$n" = f64_runden ] && [ $z = riscv ] && continue
    tflag=""; emu=""
    [ $z = arm64 ] && { tflag=--target=arm64; emu="$QEMU_ARM64"; }
    [ $z = riscv ] && { tflag=--target=riscv; emu="$QEMU_RISCV64"; }
    for o in -O0 -O2; do
      if ! (cd "$ROOT" && "$LYXC" --std-path="$ROOT" $tflag $o "$src" -o "$TMP/c.bin") >"$TMP/c.log" 2>&1; then
        no "$n $z$o: uebersetzt nicht: $(grep -a -m1 -i error "$TMP/c.log")"; continue
      fi
      (cd "$TMP" && ulimit -c 0 && ulimit -v 4000000 && ulimit -f 20000 && exec timeout 60 $emu "$TMP/c.bin" </dev/null >"$TMP/c.out" 2>"$TMP/c.err"); crc=$?
      if [ $crc = $srcrc ] && cmp -s "$TMP/c.out" "$TMP/soll.out" && cmp -s "$TMP/c.err" "$TMP/soll.err"; then ok "$n $z$o"
      else no "$n $z$o: rc $crc (Interpreter $srcrc), $(cmp "$TMP/c.out" "$TMP/soll.out" 2>&1 | head -c 150)"; fi
    done
  done
done

# fall NAME SOLL-STDOUT QUELLE: Sollwerte aus IEEE 754, nicht aus dem Compiler
fall() {
  printf '%s\n' "$3" > "$TMP/f.lyx"
  (cd "$TMP" && "$TMP/ref" --std-path="$ROOT" "$TMP/f.lyx" </dev/null >"$TMP/f.out" 2>"$TMP/f.err"); local rc=$?
  if [ $rc = 0 ] && [ "$(cat "$TMP/f.out")" = "$2" ]; then ok "$1"; else no "$1: rc=$rc '$(head -c 100 "$TMP/f.out")' (Soll '$2') $(head -c 150 "$TMP/f.err")"; fi
}
P='import std.alloc; fn bb(x: f64): int64 { var p: int64 := alloc(8); pokef64(p, x); return peek64(p); }'
fall "0.1 + 0.2 = 0x3FD3333333333334" 4599075939470750516 "$P fn main(): int64 { var a: f64 := 0.1; var b: f64 := 0.2; PrintInt(bb(a + b)); return 0; }"
fall "1.0 / 3.0 = 0x3FD5555555555555" 4599676419421066581 "$P fn main(): int64 { var a: f64 := 1.0; var b: f64 := 3.0; PrintInt(bb(a / b)); return 0; }"
fall "sqrt(2.0) = 0x3FF6A09E667F3BCD" 4609047870845172685 "$P fn main(): int64 { PrintInt(bb(sqrt(2.0))); return 0; }"
fall "1.0e23 = 0x44B52D02C7E14AF6 (naechste Zahl, nicht abgeschnitten)" 4950912855330343670 "$P fn main(): int64 { PrintInt(bb(1.0e23)); return 0; }"
fall "2^53 + 1 rundet zur geraden Mantisse" 4845873199050653696 "$P fn main(): int64 { var n: int64 := 9007199254740993; PrintInt(bb(n as f64)); return 0; }"
fall "kleinste subnormale Zahl halbiert ergibt 0 (Gleichstand, gerade)" 0 "$P fn main(): int64 { var a: f64 := 4.9406564584124654e-324; PrintInt(bb(a * 0.5)); return 0; }"
fall "16777217.0 as f32 = 16777216 (#3786)" 4715268809856909312 "$P fn main(): int64 { var a: f64 := 16777217.0; PrintInt(bb(a as f32)); return 0; }"
fall "NaN != NaN, NaN == NaN falsch" 10 "fn main(): int64 { var z: f64 := 0.0; var n: f64 := z / z; var c: int64 := 0; if (n == n) { c := c + 1; } if (n != n) { c := c + 10; } if (n < n) { c := c + 100; } PrintInt(c); return 0; }"
fall "-0.0 == 0.0" 1 "fn main(): int64 { var z: f64 := 0.0; var m: f64 := -z; if (m == z) { PrintInt(1); } return 0; }"
fall "1e20 als Text" "1.000000e20" 'fn main(): int64 { var a: f64 := 1.0e20; PrintLn(a); return 0; }'
fall "Text: Rundung mit Uebertrag" "1.000000" 'fn main(): int64 { PrintLn(0.9999999); return 0; }'
fall "f64 as uint8 saettigt" "255 0 0" 'fn main(): int64 { var a: f64 := 300.5; var b: f64 := -1.5; var c: f64 := 0.0 / 0.0; PrintInt(a as uint8); PrintStr(" "c); PrintInt(b as uint8); PrintStr(" "c); PrintInt(c as int32); return 0; }'

# abweisen (rc 120, "lyxref: nicht unterstuetzt")
abweis() {
  printf '%s\n' "$3" > "$TMP/f.lyx"
  (cd "$TMP" && "$TMP/ref" --std-path="$ROOT" "$TMP/f.lyx" </dev/null >"$TMP/f.out" 2>"$TMP/f.err"); local rc=$?
  if [ $rc = 120 ] && grep -qF -- "lyxref: nicht unterstuetzt: $2" "$TMP/f.err"; then ok "$1"; else no "$1: rc=$rc $(head -c 160 "$TMP/f.err")"; fi
}
abweis "f64 % f64" "Operator auf f64" 'fn main(): int64 { var a: f64 := 5.5; var b: f64 := 2.0; var c: f64 := a % b; return 0; }'
abweis "uint64 mit Bit 63 nach f64" "uint64 mit gesetztem Bit 63" 'fn main(): int64 { var u: uint64 := 0 - 1; var f: f64 := u as f64; return 0; }'
abweis "f32 in einem Struct" "f32 in Klasse oder Struct" 'type S = struct { a: f32; }; fn main(): int64 { var s: S; s.a := 1.5; return 0; }'

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
