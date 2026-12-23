#!/usr/bin/env bash
# tests/match_reste_3841_test.sh — #3841: Tupel-/Strukturmuster auf arm64/riscv64,
# `n: -1` im Feldmuster, negative Literale im Oder-Muster, Bindung im Oder-Muster
# und toter Zweig nach `case _` (x86 und IR waehlten verschieden).
# Gemessen wird die AUSGABE je Ziel, beide Seiten (Muster trifft / trifft nicht).
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/u.lyx" <<'EOT'
unit u;
pub type U = struct { t: int64; u: int64; };
pub fn uMuster(): int64 {
  var p: U := U { t: 0 - 2, u: 8 };
  var tu: int64 := (6, 7);
  var r: int64 := 0;
  match p { case U { t: -2, u: x } => { r := x; } case _ => { r := 1; } }
  match tu { case (6, y) => { r := r * 10 + y; } case _ => { r := 1; } }
  return r;
}
EOT
cat > "$TMP/m.lyx" <<'EOT'
import u;
type P = struct { t: int64; u: int64; w: int32; };
type Q = struct { a: f64; s: pchar; };
con K: int64 := 7;
fn main(): int64 {
  var p: P := P { t: 0 - 1, u: 5, w: 7 };
  var z: int64 := 5;
  match p { case P { t: -1, u: x } => { PrintInt(x); } case _ => { PrintStr("n"c); } }
  match p { case P { t: 1 } => { PrintStr("X"c); } case P { u: z, w: K } => { PrintStr("z"c); } case _ => { PrintStr("n"c); } }
  match p { case P { t: x } if x > 0 => { PrintStr("X"c); } case P { w: y } => { PrintInt(y); } }
  var q: Q := Q { a: 2.5, s: "hi"c };
  match q { case Q { a: f, s: s2 } => { PrintFloat(f); PrintStr(s2); } }
  var tu: int64 := (3, 4);
  match tu { case (3, y) => { PrintInt(y); } case _ => { PrintStr("n"c); } }
  match tu { case (4, y) => { PrintInt(y); } case (_, 4) => { PrintStr("k"c); } case _ => { PrintStr("n"c); } }
  match tu { case (3, 4, _) => { PrintStr("X"c); } case (K, _) => { PrintStr("X"c); } case (a, b) => { PrintInt(a * 10 + b); } }
  var v: int64 := 0 - 3;
  match v { case 1 | -3 => { PrintStr("o"c); } case _ => { PrintStr("n"c); } }
  match v { case -5..-1 | 7 => { PrintStr("r"c); } case _ => { PrintStr("n"c); } }
  match v { case 1 | -5..-4 => { PrintStr("X"c); } case _ => { PrintStr("n"c); } }
  var r: int64 := 0;
  match p { case x => { r := x.u; } }
  PrintInt(r + p.u);
  var g: f64 := 1.5;
  match g + 1.0 { case h => { PrintFloat(h); } }
  match 2 == 2 { case b => { PrintBool(b); } }
  match "ab"c { case t => { PrintStr(t); PrintInt(StrLen(t)); } }
  PrintInt(uMuster());
  PrintLn(""c);
  return 0;
}
EOT
SOLL=$'5z72.500000hi4k34orn102.500000true\nab287'

for z in linux linux:-O2 arm64:${QEMU_ARM64:-qemu-fehlt} riscv64:${QEMU_RISCV64:-qemu-fehlt}; do
  t=${z%%:*}; q=${z#*:}; opt=""; [ "$q" = "-O2" ] && { opt=-O2; q=""; }; [ "$q" = linux ] && q=""
  if [ "$q" = qemu-fehlt ]; then echo "SKIP $t: qemu fehlt"; continue; fi
  if ! "$LYXC" "$TMP/m.lyx" --std-path="$ROOT" -I "$TMP" --target="$t" $opt -o "$TMP/m.bin" > "$TMP/c.log" 2>&1; then
    bad "$t $opt: uebersetzt nicht: $(grep -im1 error "$TMP/c.log")"; continue; fi
  got=$(timeout 20 $q "$TMP/m.bin")
  if [ "$got" = "$SOLL" ]; then ok "$t $opt: $got"; else bad "$t $opt: '$got' statt '$SOLL'"; fi
done

meldet() { # name, erwarteter Text, quelltext
  printf '%s\n' "$3" > "$TMP/n.lyx"; rm -f "$TMP/n.bin"
  if "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -o "$TMP/n.bin" > "$TMP/c.log" 2>&1; then bad "$1: uebersetzt"
  elif grep -qF "$2" "$TMP/c.log"; then ok "$1"
  else bad "$1: $(grep -im1 error "$TMP/c.log")"; fi
}
meldet oder-bindung "Oder-Muster gibt es keine Bindung" 'fn main(): int64 { var v: int64 := 2; match v { case x | 2 => { } case _ => { } } return 0; }'
meldet oder-bindung-rechts "Oder-Muster gibt es keine Bindung" 'fn main(): int64 { var v: int64 := 2; match v { case 1 | 2 | x => { } case _ => { } } return 0; }'
meldet nach-wildcard "Zweig nicht erreichbar" 'fn main(): int64 { var v: int64 := 2; match v { case _ => { return 10; } case 2 => { return 20; } } return 0; }'

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
