#!/usr/bin/env bash
# tests/linux32_test.sh — #2554 (i386) und #2553 (arm32): Differenztest gegen x86-64.
#
# Jedes Programm in tests/i386_linux/ wird zweimal uebersetzt: fuer den Host
# (x86-64) und mit --target=linux-i386. Gemessen wird Ausgabe und Exit-Code. Die
# x86-64-Fassung ist die Referenz; der i386-Lauf muss dieselbe Ausgabe liefern.
# Nativ laeuft das ELF32 auf x86-64-Linux, sonst unter qemu-i386.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"
SRC="$TMP/src"; mkdir -p "$SRC"
# prog NAME: schreibt das Programm NAME.lyx (Heredoc unten) nach $SRC.
prog() { cat > "$SRC/$1.lyx"; }

trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

QEMU_I386="$(command -v qemu-i386 || true)"
prog arith64 <<'I386EOF'
fn main(): int64 {
  var a: int64 := 4294967296;
  var b: int64 := 3;
  PrintLn("start");
  PrintLn(a + b);
  PrintLn(a * b);
  PrintLn(a - 7);
  PrintLn(0 - a);
  PrintLn((a * 1000000007) / 13);
  PrintLn((a * 1000000007) % 13);
  PrintLn(a >> 3);
  PrintLn(0 - a >> 3);
  PrintLn(1 << 40);
  PrintLn(7 < 4294967297);
  var i: int64 := 0;
  var s: int64 := 0;
  while i < 100000 { s := s + i * i; i := i + 1; }
  PrintLn(s);
  return 0;
}
I386EOF
prog bools <<'I386EOF'
fn ja(b: bool): int64 { if b { return 1; } return 0; }

fn main(): int64 {
  var a: bool := true;
  var b: bool := false;
  PrintLn(ja(a && !b));
  PrintLn(ja(a && b));
  PrintLn(ja(a || b));
  PrintLn(ja(!a || b));
  PrintLn(ja(!(a && b)));
  return 0;
}
I386EOF
prog calls <<'I386EOF'
fn fib(n: int64): int64 {
  if n < 2 { return n; }
  return fib(n - 1) + fib(n - 2);
}

fn gcd(a: int64, b: int64): int64 {
  if b == 0 { return a; }
  return gcd(b, a % b);
}

fn fuenf(a: int64, b: int64, c: int64, d: int64, e: int64): int64 {
  return a * 10000 + b * 1000 + c * 100 + d * 10 + e;
}

fn gross(a: int64): int64 {
  return a * 3000000007 + 1;
}

fn main(): int64 {
  PrintLn(fib(20));
  PrintLn(gcd(1071, 462));
  PrintLn(gcd(4294967296 * 3, 4294967296 * 2));
  PrintLn(fuenf(1, 2, 3, 4, 5));
  PrintLn(gross(4294967297));
  return 0;
}
I386EOF
prog compare <<'I386EOF'
// Vergleiche mit Vorzeichen und mit Werten jenseits 2^32.
fn main(): int64 {
  var vals: int64 := 0;
  var xs: int64 := 0 - 5000000000;
  var ys: int64 := 4294967295;
  var zs: int64 := 0 - 1;
  if xs < ys { PrintLn("a"); } else { PrintLn("b"); }
  if ys < xs { PrintLn("c"); } else { PrintLn("d"); }
  if zs < 0 { PrintLn("e"); } else { PrintLn("f"); }
  if ys == 4294967295 { PrintLn("g"); } else { PrintLn("h"); }
  if xs <= xs { PrintLn("i"); } else { PrintLn("j"); }
  if ys >= 4294967296 { PrintLn("k"); } else { PrintLn("l"); }
  if xs != ys { PrintLn("m"); } else { PrintLn("n"); }
  if 2147483648 > 2147483647 { PrintLn("o"); } else { PrintLn("p"); }
  return 0;
}
I386EOF
prog divmod <<'I386EOF'
// Vorzeichen bei / und %: abschneiden zur Null, Rest folgt dem Dividenden.
fn main(): int64 {
  var xs: int64 := 0;
  var vals: int64 := 0;
  var a: int64 := 0 - 1000003;
  var i: int64 := 0;
  while i < 40 {
    var d: int64 := 1 + i * 98765;
    if i % 2 == 0 { d := 0 - d; }
    PrintLn(a / d);
    PrintLn(a % d);
    PrintLn((a * 4294967311) / d);
    PrintLn((a * 4294967311) % d);
    i := i + 1;
  }
  PrintLn(9223372036854775807 / 7);
  PrintLn(0 - 9223372036854775807 % 1000);
  return 0;
}
I386EOF
prog exit42 <<'I386EOF'
fn main(): int64 {
  return 42;
}
I386EOF
prog memory <<'I386EOF'
import std.alloc;

fn main(): int64 {
  var p: int64 := alloc(4096);
  var i: int64 := 0;
  while i < 64 {
    poke64(p + i * 8, i * 4294967311);
    i := i + 1;
  }
  var s: int64 := 0;
  i := 0;
  while i < 64 {
    s := s + peek64(p + i * 8);
    i := i + 1;
  }
  PrintLn(s);
  poke8(p, 255);
  PrintLn(peek8(p));
  poke32(p + 16, 4294967295);
  PrintLn(peek32(p + 16));
  poke16(p + 24, 65535);
  PrintLn(peek16(p + 24));
  return 0;
}
I386EOF
prog overflow <<'I386EOF'
// Multiplikation und Addition laufen modulo 2^64 wie auf x86-64.
fn main(): int64 {
  var a: int64 := 9223372036854775807;
  PrintLn(a + 1);
  PrintLn(a * 3);
  PrintLn(0 - a * 5);
  PrintLn(3037000500 * 3037000500);
  PrintLn((0 - 3037000500) * 3037000500);
  return 0;
}
I386EOF
prog print_str <<'I386EOF'
fn main(): int64 {
  PrintLn("erste Zeile");
  Print("zweite ");
  PrintLn("Zeile");
  PrintLn("");
  return 0;
}
I386EOF
prog shifts <<'I386EOF'
// Schiebungen mit Weiten 0..63 auf positiven und negativen Werten.
fn main(): int64 {
  var v: int64 := 0 - 123456789012345;
  var p: int64 := 987654321098765;
  var n: int64 := 0;
  while n < 64 {
    PrintLn(v << n);
    PrintLn(v >> n);
    PrintLn(p << n);
    PrintLn(p >> n);
    n := n + 1;
  }
  return 0;
}
I386EOF
prog strings <<'I386EOF'
fn main(): int64 {
  var s: pchar := "Lyx auf i386";
  PrintLn(StrLen(s));
  PrintLn(StrCharAt(s, 4));
  PrintLn(s);
  return 0;
}
I386EOF

# Ziel, Schalter, Laufzeit: i386 laeuft nativ auf x86-64-Linux, sonst qemu-i386;
# arm32 laeuft immer unter qemu-arm (der Host ist x86-64, nicht ARM).
QEMU_ARM="$(command -v qemu-arm || true)"
laufe_ziel() {  # $1 = Name, $2 = --target-Wert, $3 = Tag, $4 = Laufzeit-Befehl (leer = nativ)
  local name="$1" tg="$2" tag="$3" run="$4"
  if [ -n "$run" ] && ! command -v "$run" >/dev/null 2>&1; then
    nok "$name: $run fehlt -- Lauf nicht moeglich (laut, nicht still)"; return
  fi
  for src in "$SRC"/*.lyx; do
    z="$(basename "$src" .lyx)"
    if ! ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$src" -o "$TMP/$z.x64" ) >"$TMP/$z.x64.log" 2>&1; then
      nok "$z: Host-Uebersetzung schlug fehl: $(head -1 "$TMP/$z.x64.log")"; continue
    fi
    if ! ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" --target="$tg" "$src" -o "$TMP/$z.$tag" ) >"$TMP/$z.$tag.log" 2>&1; then
      nok "$z: $name-Uebersetzung schlug fehl: $(grep -m1 -i 'error\|fehler' "$TMP/$z.$tag.log")"; continue
    fi
    (ulimit -v 2000000; timeout 60 "$TMP/$z.x64" >"$TMP/$z.x64.out" 2>/dev/null); rc_x=$?
    if [ -n "$run" ]; then
      # qemu-arm braucht den vollen 4-GiB-Gastraum: kein ulimit -v hier, nur die Zeitgrenze.
      timeout 60 "$run" "$TMP/$z.$tag" >"$TMP/$z.$tag.out" 2>"$TMP/$z.$tag.err"; rc_i=$?
    else
      (ulimit -v 2000000; timeout 60 "$TMP/$z.$tag" >"$TMP/$z.$tag.out" 2>"$TMP/$z.$tag.err"); rc_i=$?
    fi
    if [ "$rc_x" -eq "$rc_i" ] && cmp -s "$TMP/$z.x64.out" "$TMP/$z.$tag.out"; then
      ok "$name $z: gleiche Ausgabe und Exit-Code ($rc_x) wie x86-64"
    else
      nok "$name $z: Abweichung (rc x86-64 $rc_x / $name $rc_i)"
      diff "$TMP/$z.x64.out" "$TMP/$z.$tag.out" | head -6
    fi
  done
}

laufe_ziel i386 linux-i386 i386 ""
laufe_ziel arm32 linux-arm32 arm "$QEMU_ARM"

# Erzeugnis am Byte nachmessen: e_machine (Offset 18) je Ziel, EM_386 = 3, EM_ARM = 40.
for paar in "i386:3" "arm:40"; do
  tag="${paar%%:*}"; soll="${paar##*:}"
  ist="$(od -An -tu1 -j18 -N1 "$TMP/exit42.$tag" | tr -d ' ')"
  if [ "$ist" = "$soll" ]; then ok "$tag: e_machine = $soll (am Erzeugnis gelesen)"
  else nok "$tag: e_machine ist $ist, erwartet $soll"; fi
done

echo "---"
echo "$PASS PASS / $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
