#!/usr/bin/env bash
# tests/enum_units_3840_test.sh — #3840: Nutzlast-Enums ueber Unitgrenzen:
# Erzeugen, `match`, `==`, `switch`, Neuzuweisung und `pub var` in Units und im
# Hauptprogramm, Raute, gleichnamige private Varianten. Ausgabe und Spitzen-
# speicher auf x86-64 (-O0/-O2), arm64 und riscv64 (die IR-Ziele muessen den von
# sema umgeschriebenen Unit-Baum nehmen), dazu die Ablehnungen und `.lyu`.
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD
LYXC=${LYXC:-./lyxc}
LYXC_ABS=$(readlink -f "$LYXC")
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/ea.lyx" <<'EOT'
unit ea;
pub enum P { Ok(int64), Flt(f64), Txt(pchar), Nix }
enum Priv { Hat(int64), Leer }
pub var gp: P := Ok(7);
pub fn mk(i: int64): P { if (i == 0) { return Nix; } if (i == 1) { return Flt(2.5); } if (i == 2) { return Txt("tx"c); } return Ok(i); }
pub fn zeig(p: P) { match p { case Ok(v) => { PrintInt(v); } case Flt(f) => { PrintFloat(f); } case Txt(s) => { PrintStr(s); } case Nix => { PrintStr("-"c); } } }
pub fn ist(p: P): int64 { if (p == Nix) { return 1; } if (p != P.Nix) { switch (p) { case Ok: { return 2; } case Flt: { return 3; } default: { return 4; } } } return 0; }
pub fn inA(): int64 {
  var e: P := Ok(1); zeig(e); e := Flt(1.5); zeig(e); e := mk(0); zeig(e);
  var h: Priv := Hat(41); match h { case Hat(v) => { PrintInt(v); } case Leer => {} } h := Leer; if (h == Leer) { PrintStr("L"c); }
  zeig(gp); gp := Ok(8); zeig(gp); match gp { case Ok(v) => { PrintInt(v); } case _ => {} }
  var s: int64 := 0; var i: int64 := 0;
  while (i < 3000000) { var t: P := Ok(i); match t { case Ok(v) => { s := s + v; } case _ => {} } i := i + 1; }
  PrintInt(s); return 0;
}
EOT
cat > "$TMP/eb.lyx" <<'EOT'
unit eb;
import ea;
enum Priv { Voll(int64, int64), Hat(int64), Leer }
pub fn inB(): int64 {
  var e: P := mk(5); zeig(e); PrintInt(ist(e)); e := Txt("eb"c); zeig(e); if (e == Nix) { PrintStr("!"c); } e := Nix; zeig(e); PrintInt(ist(e));
  var h: Priv := Voll(2, 3); match h { case Voll(a, b) => { PrintInt(a); PrintInt(b); } case _ => {} } h := Hat(9); match h { case Hat(v) => { PrintInt(v); } case _ => {} }
  return 0;
}
EOT
cat > "$TMP/m.lyx" <<'EOT'
import ea;
import eb;
fn main(): int64 {
  inA(); PrintStr("|"c); inB(); PrintStr("|"c);
  var i: int64 := 0; while (i < 4) { var p: P := mk(i); zeig(p); PrintInt(ist(p)); i := i + 1; }
  var q: P := Ok(11); zeig(q); q := Flt(0.5); match q { case Flt(f) => { PrintFloat(f); } case _ => {} }
  q := Txt("mm"c); match q { case Txt(s) => { PrintStr(s); } case _ => {} }
  q := Nix; if (q == Nix) { PrintStr("N"c); } switch (q) { case P.Nix: { PrintStr("S"c); break; } default: { PrintStr("d"c); break; } }
  zeig(gp); gp := Ok(12); zeig(gp); if (gp != Nix) { PrintStr("g"c); } match gp { case Ok(v) => { PrintInt(v); } case _ => {} }
  PrintLn(""c); return 0;
}
EOT
SOLL="11.500000-41L7884499998500000|52eb-1239|-12.5000003tx432110.500000mmNS812g12"
[ -x /usr/bin/time ] || { echo "SKIP: /usr/bin/time fehlt"; exit 77; }

for z in linux linux:-O2 arm64:${QEMU_ARM64:-qemu-fehlt} riscv64:${QEMU_RISCV64:-qemu-fehlt}; do
  t=${z%%:*}; q=${z#*:}; opt=""; [ "$q" = "-O2" ] && { opt=-O2; q=""; }; [ "$q" = linux ] && q=""
  if [ "$q" = qemu-fehlt ]; then echo "SKIP $t: qemu fehlt"; continue; fi
  if ! "$LYXC" "$TMP/m.lyx" --std-path="$ROOT" -I "$TMP" --target="$t" $opt -o "$TMP/m.bin" > "$TMP/c.log" 2>&1; then
    bad "$t $opt: uebersetzt nicht: $(grep -im1 error "$TMP/c.log")"; continue; fi
  got=$(ulimit -v 4000000; /usr/bin/time -o "$TMP/kb" -f '%M' timeout 60 $q "$TMP/m.bin")
  kb=$(tail -1 "$TMP/kb")
  if [ "$got" = "$SOLL" ]; then ok "$t $opt Werte"; else bad "$t $opt: '$got'"; fi
  if [ "$kb" -lt 60000 ]; then ok "$t $opt Speicher ${kb} kB"; else bad "$t $opt: ${kb} kB"; fi
done

meldet() { # name, erwarteter Text, quelltext
  printf '%s\n' "$3" > "$TMP/n.lyx"
  if "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/n.bin" > "$TMP/c.log" 2>&1; then bad "$1: uebersetzt"
  elif grep -qF "$2" "$TMP/c.log"; then ok "$1"
  else bad "$1: $(grep -im1 error "$TMP/c.log")"; fi
}
meldet privat "ist in Unit 'ea' nicht pub" 'import ea; fn main(): int64 { var h := Hat(1); return 0; }'
meldet kollision "Variantenname schon" 'import ea; enum F { Ok(int64), Z } fn main(): int64 { return 0; }'
meldet fremd-global "gehoert nicht zum deklarierten Typ" 'import ea; enum F { B(int64, int64), Z } fn main(): int64 { gp := B(1, 2); return 0; }'
meldet lueckig "does not cover variant" 'import ea; fn main(): int64 { var p: P := mk(1); match p { case Ok(v) => {} case Nix => {} } return 0; }'

# `.lyu`: sie traegt die Nutzlast nicht. `pub` wird beim Erzeugen abgewiesen; ein
# privates Enum steckt fertig umgeschrieben im IR der Unit (arm64).
if "$LYXC" "$TMP/ea.lyx" --std-path="$ROOT" --compile-unit -o "$TMP/ea.lyu" > "$TMP/c.log" 2>&1; then bad "lyu-pub: erzeugt"
elif grep -qF "eine .lyu traegt die Nutzlast nicht" "$TMP/c.log"; then ok "lyu-pub"
else bad "lyu-pub: $(grep -im1 error "$TMP/c.log")"; fi
mkdir -p "$TMP/q" "$TMP/c"
printf 'unit pv;\nenum Q { Ja(int64), Nein }\npub fn f(x: int64): int64 { var e: Q := Ja(x); match e { case Ja(v) => { return v; } case _ => {} } return 0; }\n' > "$TMP/q/pv.lyx"
printf 'import pv;\nfn main(): int64 { PrintInt(f(5)); return 0; }\n' > "$TMP/c/k.lyx"
q=${QEMU_ARM64:-}
if [ -n "$q" ]; then
  "$LYXC" "$TMP/q/pv.lyx" --std-path="$ROOT" --compile-unit --target=arm64 -o "$TMP/c/pv.lyu" > "$TMP/c.log" 2>&1
  got=$(cd "$TMP/c" && "$LYXC_ABS" k.lyx --std-path="$ROOT" -I "$TMP/c" --target=arm64 -o k > c.log 2>&1 && $q ./k)
  if [ "$got" = 5 ]; then ok "lyu-privat arm64"; else bad "lyu-privat arm64: '$got' $(grep -im1 error "$TMP/c/c.log")"; fi
fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
