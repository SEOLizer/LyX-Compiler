#!/usr/bin/env bash
# tests/ilp32_schmale_elemente_test.sh -- #3284 (Punkt 1): Elementbreite schmaler
# Ganzzahlen auf ILP32 (linux-i386 = 16, linux-arm32 = 15).
#
# Das Layout legte [N]int16/int8/uint16/u8/char im Struct 2-Byte- bzw. 1-Byte-dicht
# an, der Indexzugriff schritt aber 8 Byte. Folge: a[1] lag auf dem Feld hinter dem
# Array, und ein Schreiben dorthin verstellte es (x=99 statt a[1]=2).
#
# Gemessen wird der WERT: dieselben Programme laufen auf x86-64 (Referenz),
# unter qemu-i386 bzw. qemu-arm, und die Ausgaben muessen byte-gleich sein.
# Dazu der erwartete Text, damit x86-64 selbst nicht die Referenz verfaelscht.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

QEMU_I386="$(command -v qemu-i386 || true)"
QEMU_ARM="$(command -v qemu-arm || true)"
if [ -z "$QEMU_I386" ] || [ -z "$QEMU_ARM" ]; then nok "qemu-i386 und qemu-arm muessen installiert sein"; echo "$PASS PASS / $FAIL FAIL"; exit 1; fi

# Struct mit schmalen Arrays neben einem Feld: wer den Index falsch schreibt, trifft x.
cat > "$TMP/struct.lyx" <<'LYXEOF'
import src.std.io;
type R = struct { a: [4]int16; x: int64; };
type Z = struct { a: [4]int8; x: int64; };
type U = struct { a: [2]uint16; x: int64; };
fn main(): int64 {
  var r: R;
  r.a[0] := 1; r.a[1] := 2; r.a[2] := 3; r.a[3] := 4; r.x := 99;
  PrintLn(r.a[0]); PrintLn(r.a[1]); PrintLn(r.a[2]); PrintLn(r.a[3]); PrintLn(r.x);
  var z: Z;
  z.a[0] := 5; z.a[1] := 6; z.a[2] := 7; z.a[3] := 8; z.x := 77;
  PrintLn(z.a[0]); PrintLn(z.a[1]); PrintLn(z.a[2]); PrintLn(z.a[3]); PrintLn(z.x);
  var u: U;
  u.a[0] := 65535; u.a[1] := 1; u.x := 55;
  PrintLn(u.a[0]); PrintLn(u.a[1]); PrintLn(u.x);
  return 0;
}
LYXEOF

# Lokale Arrays, Vorzeichen, Parameter und Klassenfelder (Klasse: Feld hinter dem Array).
cat > "$TMP/lokal.lyx" <<'LYXEOF'
import src.std.io;
type C = class { w: [4]int16; k: [2]int8; tail: int64; fn Init() { self.tail := 5; } }
fn zeige(a: [4]int16, i: int64): int64 { return a[i]; }
fn main(): int64 {
  var l: [4]int16;
  l[0] := 10; l[1] := 20; l[2] := 0 - 300; l[3] := 40;
  PrintLn(l[0] + l[1] + l[2] + l[3]);
  PrintLn(zeige(l, 2));
  var k: [4]int8;
  k[0] := 1; k[1] := 0 - 2; k[2] := 127; k[3] := 4;
  PrintLn(k[1]); PrintLn(k[2]);
  var c: C := new C();
  c.w[1] := 7; c.w[3] := 9; c.k[1] := 0 - 3; c.tail := 11;
  PrintLn(c.w[1]); PrintLn(c.w[3]); PrintLn(c.k[1]); PrintLn(c.tail);
  return 0;
}
LYXEOF

# Erwartete Ausgaben (Gegenprobe zur Referenz, nicht nur Gleichheit).
cat > "$TMP/struct.erw" <<'ERWEOF'
1
2
3
4
99
5
6
7
8
77
65535
1
55
ERWEOF
cat > "$TMP/lokal.erw" <<'ERWEOF'
-230
-300
-2
127
7
9
-3
11
ERWEOF

baue() {  # $1 Name, $2 --target-Wert (leer = Host x86-64), $3 Tag
  local tgs=(); [ -n "$2" ] && tgs=(--target="$2")
  ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "${tgs[@]}" "$TMP/$1.lyx" -o "$TMP/$1.$3" ) >"$TMP/$1.$3.log" 2>&1
}

for n in struct lokal; do
  if baue "$n" "" x64 && ( ulimit -v 2000000; timeout 30 "$TMP/$n.x64" ) >"$TMP/$n.x64.out" 2>&1 && cmp -s "$TMP/$n.x64.out" "$TMP/$n.erw"; then
    ok "$n: x86-64 liefert die erwartete Ausgabe (Referenz)"
  else nok "$n: x86-64 weicht von der Erwartung ab ($(grep -m1 -i error "$TMP/$n.x64.log" | cut -c1-100))"; fi

  for tg in linux-i386 linux-arm32; do
    tag="${tg#linux-}"
    if [ "$tag" = i386 ]; then run="$QEMU_I386"; else run="$QEMU_ARM"; fi
    if baue "$n" "$tg" "$tag"; then
      if timeout 30 $run "$TMP/$n.$tag" >"$TMP/$n.$tag.out" 2>&1 && cmp -s "$TMP/$n.x64.out" "$TMP/$n.$tag.out"; then
        ok "$n: $tg gleiche Ausgabe wie x86-64 (Elemente 1/2 Byte, Struct, Parameter, Klasse)"
      else nok "$n: $tg Ausgabe weicht von x86-64 ab: $(head -c 200 "$TMP/$n.$tag.out" | tr '\n' '|')"; fi
    else nok "$n: $tg uebersetzt nicht: $(grep -m1 -iE 'error' "$TMP/$n.$tag.log" | cut -c1-100)"; fi
  done
done

echo "$PASS PASS / $FAIL FAIL"
[ "$FAIL" = "0" ]
