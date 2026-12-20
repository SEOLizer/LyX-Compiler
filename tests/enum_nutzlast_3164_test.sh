#!/usr/bin/env bash
# tests/enum_nutzlast_3164_test.sh — #3164: Enums mit Nutzlast (Tagged Union).
# Gemessen werden WERTE auf x86-64 (-O0/-O2), arm64 und riscv64 (qemu), beide
# Seiten (Err trifft Ok NICHT) und die lauten Ablehnungen.
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD
LYXC=${LYXC:-./lyxc}
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/t.lyx" <<'LYX'
import std.io;

enum E { Ok(int64), Nix, Paar(int64, int64), Gleit(f64) }
enum IoError { NichtGefunden, Abgeschnitten(int64) = 4294967295 }
enum Wrap { Leer, In(E, pchar) }

fn wert(e: E): int64 {
  match e {
    case Ok(v) => { return v; }
    case Nix => { return 100; }
    case E.Paar(a, b) => { return a * 1000 + b; }
    case Gleit(g) => { return (g * 2.0) as int64; }
  }
  return 0 - 7;
}

fn io(e: IoError): int64 {
  match e {
    case Abgeschnitten(n) if n > 5 => { return n; }
    case Abgeschnitten(_) => { return 2; }
    case IoError.NichtGefunden => { return 1; }
  }
  return 0 - 7;
}

fn tief(w: Wrap): int64 {
  match w {
    case In(inner, s) => {
      PrintStr(s);
      match inner {
        case Ok(v) => { return v; }
        case _ => { return 0 - 2; }
      }
    }
    case Leer => { return 3; }
  }
  return 0 - 7;
}

fn mache(n: int64): E { return Ok(n); }

fn main(): int64 {
  var a: E := Ok(41);
  PrintInt(wert(a)); PrintStr("\n");
  PrintInt(wert(Nix)); PrintStr("\n");
  PrintInt(wert(E.Nix)); PrintStr("\n");
  PrintInt(wert(E.Paar(3, 4))); PrintStr("\n");
  PrintInt(wert(Gleit(2.5))); PrintStr("\n");
  PrintInt(wert(mache(7))); PrintStr("\n");
  PrintInt(io(Abgeschnitten(7))); PrintStr("\n");
  PrintInt(io(Abgeschnitten(3))); PrintStr("\n");
  PrintInt(io(NichtGefunden)); PrintStr("\n");
  PrintInt(tief(In(Ok(9), "s:"))); PrintStr("\n");
  PrintInt(tief(Leer)); PrintStr("\n");
  var nOk: int64 := 0;
  var i: int64 := 0;
  var summe: int64 := 0;
  while (i < 2000) {
    var x: E := Nix;
    if (i % 2 == 0) { x := Ok(i); }
    var r: int64 := match x { case Ok(v) => v case _ => 0 };
    summe := summe + r;
    match x { case Ok(_) => { nOk := nOk + 1; } case _ => { } }
    i := i + 1;
  }
  PrintInt(summe); PrintStr(" "); PrintInt(nOk); PrintStr("\n");
  return 0;
}
LYX
SOLL="41 100 100 3004 5 7 7 2 1 s:9 3 999000 1000 "

lauf() { # name, qemu, Schalter...
  local name=$1 q=$2; shift 2
  if ! "$LYXC" "$TMP/t.lyx" --std-path="$ROOT" "$@" -o "$TMP/t.bin" > "$TMP/c.log" 2>&1; then
    bad "$name: Bau: $(grep -i error "$TMP/c.log" | head -3)"; return
  fi
  local ist; ist=$(timeout 60 $q "$TMP/t.bin" | tr '\n' ' ')
  if [ "$ist" = "$SOLL" ]; then ok "$name"; else bad "$name: '$ist' statt '$SOLL'"; fi
}
lauf x86-O0 "" -O0
lauf x86-O2 "" -O2
if [ -n "${QEMU_ARM64:-}" ]; then lauf arm64 "$QEMU_ARM64" --target=arm64; else echo "SKIP: arm64 (kein qemu)"; fi
if [ -n "${QEMU_RISCV64:-}" ]; then lauf riscv64 "$QEMU_RISCV64" --target=riscv64; else echo "SKIP: riscv64 (kein qemu)"; fi

meldet() { # name, Meldungsteil, Programmtext
  printf 'enum E { Ok(int64), Err(int64), Nix }\n%s\n' "$3" > "$TMP/n.lyx"
  if "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -o "$TMP/n.bin" > "$TMP/c.log" 2>&1; then
    bad "$1: uebersetzt"
  elif grep -qF -- "$2" "$TMP/c.log"; then ok "$1"
  else bad "$1: andere Meldung: $(grep -i error "$TMP/c.log" | head -2)"; fi
}
M='fn main(): int64 { var e: E := Err(7); '
meldet fehlende-variante "does not cover variant 'Nix'" "$M match e { case Ok(v) => {} case Err(x) => {} } return 0; }"
meldet waechter-deckt-nicht "does not cover variant 'Ok'" "$M match e { case Ok(v) if v > 0 => {} case Err(x) => {} case Nix => {} } return 0; }"
meldet bindungszahl "Anzahl der Bindungen" "$M match e { case Ok(a, b) => {} case _ => {} } return 0; }"
meldet int-muster "nur seine Varianten" "$M match e { case 1 => {} case _ => {} } return 0; }"
meldet vergleich "Vergleichsoperatoren" "$M if (e == Nix) { return 1; } return 0; }"
meldet switch "switch" "$M switch (e) { case Nix: { return 1; } } return 0; }"
meldet stellenzahl "falsche Anzahl" "fn main(): int64 { var e: E := Ok(1, 2); return 0; }"
meldet f64-in-int "Argumenttyp" "fn main(): int64 { var e: E := Ok(2.5); return 0; }"
meldet modulebene "auf Modulebene" "var g: E := Nix; fn main(): int64 { return 0; }"
meldet marke-zu-gross "ausserhalb von 0..4294967295" "enum F { A(int64) = 4294967296 } fn main(): int64 { return 0; }"
meldet folgemarke-zu-gross "ausserhalb von 0..4294967295" "enum F { A(int64) = 4294967295, B } fn main(): int64 { return 0; }"
meldet doppelter-name "Variantenname schon" "enum F { A(int64), Ok(f64) } fn main(): int64 { return 0; }"
meldet typ-nicht-erlaubt "erlaubt sind" "enum F { A(int32) } fn main(): int64 { return 0; }"
meldet klammer-ohne-nutzlast "Muster mit Klammern" "enum P { R, G } fn main(): int64 { var p: P := R; match p { case R(x) => {} case _ => {} } return 0; }"

printf 'unit u;\npub enum U { UA(int64), UB }\n' > "$TMP/u.lyx"
printf 'import u;\nfn main(): int64 { return 0; }\n' > "$TMP/n.lyx"
if "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/n.bin" > "$TMP/c.log" 2>&1; then bad "unit: uebersetzt"
elif grep -q "ueber Unitgrenzen" "$TMP/c.log"; then ok "unit"
else bad "unit: $(grep -i error "$TMP/c.log" | head -2)"; fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
