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
for o in O0 O2 O3 Osafe; do lauf x86-$o "" -$o; done
if [ -n "${QEMU_ARM64:-}" ]; then lauf arm64 "$QEMU_ARM64" --target=arm64; else echo "SKIP: arm64 (kein qemu)"; fi
if [ -n "${QEMU_RISCV64:-}" ]; then lauf riscv64 "$QEMU_RISCV64" --target=riscv64; else echo "SKIP: riscv64 (kein qemu)"; fi

# Zweites Programm: OHNE jeden Import (alloc darf nicht vorausgesetzt sein),
# berechnete f64-Nutzlast, Ok(41)/Err(7) und die Gegenseite mit Zaehler.
cat > "$TMP/k.lyx" <<'LYX'
enum E { Ok(int64), Err(int64), Gleit(f64) }
fn halb(x: f64): f64 { return x / 2.0; }
fn main(): int64 {
  var okZahl: int64 := 0;
  var summe: int64 := 0;
  var h: f64 := 1.25;
  var i: int64 := 0;
  while (i < 4) {
    var e: E := Err(7);
    if (i == 0) { e := Ok(41); }
    if (i == 2) { e := Gleit(h * 2.0); }
    if (i == 3) { e := Gleit(halb(5.0)); }
    match e {
      case Ok(v) => { okZahl := okZahl + 1; summe := summe + v * 1000; }
      case Err(x) => { summe := summe + x * 100; }
      case Gleit(g) => { summe := summe + (g * 2.0) as int64; }
    }
    i := i + 1;
  }
  if (summe != 41710) { return 1; }
  if (okZahl != 1) { return 2; }
  return 42;
}
LYX
kurz() { # name, qemu, Schalter...
  local name=$1 q=$2; shift 2
  if ! "$LYXC" "$TMP/k.lyx" --std-path="$ROOT" "$@" -o "$TMP/k.bin" > "$TMP/c.log" 2>&1; then
    bad "$name: Bau: $(grep -i error "$TMP/c.log" | head -3)"; return
  fi
  timeout 60 $q "$TMP/k.bin"; local rc=$?
  if [ "$rc" = 42 ]; then ok "$name"; else bad "$name: rc=$rc statt 42"; fi
}
for o in O0 O2 O3 Osafe; do kurz ohne-import-$o "" -$o; done
[ -n "${QEMU_ARM64:-}" ] && kurz ohne-import-arm64 "$QEMU_ARM64" --target=arm64
[ -n "${QEMU_RISCV64:-}" ] && kurz ohne-import-riscv64 "$QEMU_RISCV64" --target=riscv64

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
meldet blankes-bindemuster "nur seine Varianten" "$M match e { case x => {} } return 0; }"
meldet leere-bindung "Bindungsname" "$M match e { case Ok() => {} case _ => {} } return 0; }"
meldet komma-am-ende "Bindungsname" "$M match e { case Ok(v,) => {} case _ => {} } return 0; }"
meldet pub-enum "ueber Unitgrenzen" "pub enum F { A(int64) } fn main(): int64 { return 0; }"
meldet vergleich "zwischen einer als dieses Enum" "$M if (e < Nix) { return 1; } return 0; }"
meldet vergleich-werte "gegen eine Variante ohne Nutzlast" "$M var f: E := Nix; if (e == f) { return 1; } return 0; }"
meldet vergleich-nutzlast "zwischen einer als dieses Enum" "$M if (e == Ok(1)) { return 1; } return 0; }"
meldet vergleich-aufruf "zwischen einer als dieses Enum" "$M var x := Nix; if (x == Nix) { return 1; } return 0; }"
meldet vergleich-element "zwischen einer als dieses Enum" "$M var a: array<E>; push(a, Nix); if (a[0] == Nix) { return 1; } return 0; }"
meldet switch-element "nur ueber eine als dieses Enum" "$M var a: array<E>; push(a, Nix); switch (a[0]) { case Nix: { return 1; } } return 0; }"
meldet switch-klammern "nur eine Variante" "$M switch (e) { case Ok(1): { return 1; } } return 0; }"
meldet stellenzahl "falsche Anzahl" "fn main(): int64 { var e: E := Ok(1, 2); return 0; }"
meldet f64-in-int "Argumenttyp" "fn main(): int64 { var e: E := Ok(2.5); return 0; }"
meldet typ-fremd "gehoert nicht zum deklarierten Typ" "enum E { Ok(int64), Nix } enum F { B(int64, int64, int64), Z } fn main(): int64 { var f: F := Ok(7); return 0; }"
meldet typ-zuweisung "gehoert nicht zum deklarierten Typ" "enum E { Ok(int64), Nix } enum F { B(int64, int64, int64), Z } fn main(): int64 { var e: E := Ok(1); e := B(1, 2, 3); return 0; }"
meldet typ-modul "gehoert nicht zum deklarierten Typ" "enum E { Ok(int64), Nix } var g: int64 := Ok(7); fn main(): int64 { return 0; }"
meldet con-enum "nicht als" "con g: E := Nix; fn main(): int64 { return 0; }"
meldet marke-zu-gross "ausserhalb von 0..4294967295" "enum F { A(int64) = 4294967296 } fn main(): int64 { return 0; }"
meldet folgemarke-zu-gross "ausserhalb von 0..4294967295" "enum F { A(int64) = 4294967295, B } fn main(): int64 { return 0; }"
meldet doppelter-name "Variantenname schon" "enum F { A(int64), Ok(f64) } fn main(): int64 { return 0; }"
meldet typ-nicht-erlaubt "erlaubt sind" "enum F { A(int32) } fn main(): int64 { return 0; }"
meldet klammer-ohne-nutzlast "Muster mit Klammern" "enum P { R, G } fn main(): int64 { var p: P := R; match p { case R(x) => {} case _ => {} } return 0; }"

printf 'unit u;\nenum U { UA(int64), UB }\n' > "$TMP/u.lyx"
printf 'import u;\nfn main(): int64 { return 0; }\n' > "$TMP/n.lyx"
if "$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/n.bin" > "$TMP/c.log" 2>&1; then bad "unit: uebersetzt"
elif grep -q "ueber Unitgrenzen" "$TMP/c.log"; then ok "unit"
else bad "unit: $(grep -i error "$TMP/c.log" | head -2)"; fi

echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
