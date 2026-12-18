#!/usr/bin/env bash
# tests/is_type_test.sh — #1094: Typtest `is`.
#
# Der Operator wurde angenommen und übersetzt, lieferte zur Laufzeit aber
# KONSTANT `false` — auch dort, wo der Typ zutraf. Der negative Fall war
# deshalb zufällig richtig; ein Test, der nur `x is pchar` prüft, wäre grün
# gewesen und hätte nichts gemessen. Jeder Fall hier kommt daher paarweise:
# der zutreffende UND der nicht zutreffende.
#
# Die drei Wege endeten alle bei `false`: die erwartete VMT-Adresse wurde aus
# der eigenen Codeposition gerechnet statt aus der Patch-Tabelle, jeder
# Nicht-Klassentyp fiel auf `zeroRax`, ein frei erfundener Typname ebenso.
#
# Der wichtigste Fall ist die Vererbung: `b is A` bei `B extends A` muss wahr
# sein — genau dafür gibt es den Operator. Ein Test nur über `b is B` hätte
# eine Implementierung durchgehen lassen, die bloß die eigene VMT vergleicht.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
# #2048: Emulatorname einmal ueber den Helfer (arm64 und riscv64 unter qemu).
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

# #3235: `x is T` lief auf arm64, riscv, wasm32, esp32 und lyxos gar nicht
# (Knotenart 72). Jeder Fall laeuft daher auf ALLEN Zielen, die hier laufen
# koennen: x86 direkt, arm64 und riscv64 unter qemu. lyxos, wasm32 und esp32
# werden nur uebersetzt -- ein Abbruch mit "Knotenart" ist dort der Befund.
# Ein Fehlen des Emulators ist SKIP, kein Gruen.
_lauf() { # name, ziel ("" = Host), emulator, erwartet, binaer
  local nm="$1" z="$2" emu="$3" want="$4" bin="$5" got rc
  local tf=(); [ -n "$z" ] && tf=(--target="$z")
  if ! ( cd "$TMP" && ulimit -v 4000000; timeout 300 "$LYXC" --std-path="$ROOT" "${tf[@]}" c.lyx -o "$bin" ) > "$TMP/c.$z.log" 2>&1; then
    echo "FAIL $nm [${z:-x86}]: uebersetzt nicht: $(grep -i error "$TMP/c.$z.log" | head -1)"; FAIL=$((FAIL+1)); return
  fi
  if [ -z "$emu" ]; then
    got="$( ( ulimit -v 4000000; timeout 10 "$bin" 2>/dev/null ) )"; rc=$?
  else
    got="$( ( ulimit -v 4000000; timeout 10 $emu "$bin" 2>/dev/null ) )"; rc=$?
  fi
  if [ "$rc" -ge 128 ]; then echo "FAIL $nm [${z:-x86}]: ABSTURZ (rc=$rc)"; FAIL=$((FAIL+1)); return; fi
  if [ "$got" = "$want" ]; then echo "PASS $nm [${z:-x86}]"; PASS=$((PASS+1))
  else echo "FAIL $nm [${z:-x86}]: '$got' erwartet '$want'"; FAIL=$((FAIL+1)); fi
}

out() { # name, quelltext, erwartete ausgabe, [unit-quelltext als isunit.lyx]
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP"/isunit.lyx
  if [ -n "$4" ]; then printf '%s\n' "$4" > "$TMP/isunit.lyx"; fi
  _lauf "$1" "" "" "$3" "$TMP/c.x86"
  if [ -n "$QEMU_ARM64" ]; then _lauf "$1" arm64 "$QEMU_ARM64 -L /usr/aarch64-linux-gnu" "$3" "$TMP/c.arm64"
  else echo "SKIP $1 [arm64]: kein qemu-aarch64"; fi
  if [ -n "$QEMU_RISCV64" ]; then _lauf "$1" riscv64 "$QEMU_RISCV64 -L /usr/riscv64-linux-gnu" "$3" "$TMP/c.riscv64"
  else echo "SKIP $1 [riscv64]: kein qemu-riscv64"; fi
  # Nur Uebersetzen. Jeder Abbruch ist rot, auch ein anderer als "Knotenart":
  # ein Abbruch im neuen Lowering ist genau der Befund. esp32 ist freistehend:
  # IntToStr braucht dort einen Puffer (#1848), f64-Konstanten gehen nicht
  # (#2149). Esp32 steht daher nur in den Faellen, die ohne diese Builtins
  # auskommen -- das 5. Argument nennt die Ziele.
  local zl="${5:-lyxos wasm32}"
  for z in $zl; do
    if ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" --target="$z" c.lyx -o "$TMP/c.$z" ) > "$TMP/c.$z.log" 2>&1; then
      :
    else
      echo "FAIL $1 [$z]: uebersetzt nicht: $(tail -1 "$TMP/c.$z.log")"; FAIL=$((FAIL+1))
    fi
  done
  case " $zl " in *" esp32 "*) ;; *) echo "SKIP $1 [esp32]: nicht gewaehlt (IntToStr braucht Puffer, #1848)";; esac
}

rejects() { # name, quelltext, erwartete meldung
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP/c"
  got=$( cd "$TMP" && "$LYXC" --std-path="$ROOT" c.lyx -o "$TMP/c" 2>&1)
  if echo "$got" | grep -q "$3"; then echo "PASS $1 (abgewiesen)"; PASS=$((PASS+1))
  else echo "FAIL $1: nicht abgewiesen — '$(echo "$got" | tail -1)'"; FAIL=$((FAIL+1)); fi
  for z in arm64 riscv64; do
    got=$( cd "$TMP" && "$LYXC" --std-path="$ROOT" --target="$z" c.lyx -o "$TMP/c.$z" 2>&1)
    if echo "$got" | grep -q "$3"; then echo "PASS $1 [$z] (abgewiesen)"; PASS=$((PASS+1))
    else echo "FAIL $1 [$z]: nicht abgewiesen — '$(echo "$got" | tail -1)'"; FAIL=$((FAIL+1)); fi
  done
}

# --- Eingebaute Typen: der Repro aus dem Issue ---------------------------
out "Repro: x is int64 bei int64" 'import std.io;
fn main(): int64 {
    var x: int64 := 1;
    if (x is int64) { PrintLn("wahr"); } else { PrintLn("falsch"); }
    return 0;
}' 'wahr'

# Die Gegenprobe zum Repro. Ohne sie bewiese ein „wahr" nur, dass jetzt
# konstant `true` herauskommt — der gleiche Fehler mit umgekehrtem Vorzeichen.
out "x is pchar bei int64 bleibt falsch" 'import std.io;
fn main(): int64 {
    var x: int64 := 1;
    if (x is pchar) { PrintLn("wahr"); } else { PrintLn("falsch"); }
    return 0;
}' 'falsch'

out "pchar, f64 und bool je zutreffend und nicht" 'import std.io;
fn main(): int64 {
    var s: pchar := "a"c;
    var f: f64   := 1.5;
    var b: bool  := true;
    if (s is pchar) { PrintLn("1"); } else { PrintLn("0"); }
    if (s is f64)   { PrintLn("1"); } else { PrintLn("0"); }
    if (f is f64)   { PrintLn("1"); } else { PrintLn("0"); }
    if (f is int64) { PrintLn("1"); } else { PrintLn("0"); }
    if (b is bool)  { PrintLn("1"); } else { PrintLn("0"); }
    if (b is pchar) { PrintLn("1"); } else { PrintLn("0"); }
    return 0;
}' '1
0
1
0
1
0'

# Schreibvarianten bezeichnen denselben Typ — u64 und uint64 duerfen sich
# nicht unterscheiden, sonst haenge die Antwort an der Schreibweise.
out "u64 und uint64 sind derselbe Typ" 'import std.io;
fn main(): int64 {
    var a: u64 := 1;
    if (a is uint64) { PrintLn("1"); } else { PrintLn("0"); }
    if (a is u64)    { PrintLn("1"); } else { PrintLn("0"); }
    if (a is u32)    { PrintLn("1"); } else { PrintLn("0"); }
    return 0;
}' '1
1
0'

# --- Klassen: Laufzeitpruefung ------------------------------------------
out "a is A bei Klasse" 'import std.io;
type A = class { v: int64; };
fn main(): int64 {
    var a: A := new A();
    if (a is A) { PrintLn("wahr"); } else { PrintLn("falsch"); }
    return 0;
}' 'wahr'

out "a is B bei unverwandter Klasse" 'import std.io;
type A = class { v: int64; };
type B = class { w: int64; };
fn main(): int64 {
    var a: A := new A();
    if (a is B) { PrintLn("wahr"); } else { PrintLn("falsch"); }
    return 0;
}' 'falsch'

# Der Kernfall: die Ableitung IST auch die Basis. Eine Implementierung, die
# nur die eigene VMT vergleicht, faellt genau hier durch.
out "b is A bei B extends A" 'import std.io;
type A = class { v: int64; };
type B = class extends A { w: int64; };
fn main(): int64 {
    var b: B := new B();
    if (b is B) { PrintLn("1"); } else { PrintLn("0"); }
    if (b is A) { PrintLn("1"); } else { PrintLn("0"); }
    return 0;
}' '1
1'

# ... aber nicht umgekehrt: eine Basis ist keine Ableitung.
out "a is B bei B extends A ist falsch" 'import std.io;
type A = class { v: int64; };
type B = class extends A { w: int64; };
fn main(): int64 {
    var a: A := new A();
    if (a is B) { PrintLn("wahr"); } else { PrintLn("falsch"); }
    return 0;
}' 'falsch'

# Der eigentliche Zweck des Operators: eine Variable des Basistyps, die zur
# LAUFZEIT eine Ableitung haelt. Statisch waere die Antwort hier `A` — nur die
# VMT weiss es besser. Die Klassen brauchen dafuer eine Methode: eine Klasse
# OHNE Methode bekommt struct-Layout und traegt gar keine VMT (§20.1).
out "Basistyp-Variable mit Ableitung darin" 'import std.io;
type A = class { v: int64; virtual fn K(): int64 { return 1; } };
type B = class extends A { w: int64; override fn K(): int64 { return 2; } };
fn hol(n: int64): A { if (n == 1) { return new B(); } return new A(); }
fn main(): int64 {
    var x: A := hol(1);
    var y: A := hol(0);
    if (x is B) { PrintLn("1"); } else { PrintLn("0"); }
    if (y is B) { PrintLn("1"); } else { PrintLn("0"); }
    if (y is A) { PrintLn("1"); } else { PrintLn("0"); }
    return 0;
}' '1
0
1'

# Ueber drei Stufen — die Vorfahrenkette muss ganz gelaufen werden, in beiden
# Faellen: zur Laufzeit ueber die VMT und statisch ueber die Layout-Kette.
out "Kette ueber drei Stufen (mit VMT)" 'import std.io;
type A = class { v: int64; virtual fn K(): int64 { return 1; } };
type B = class extends A { w: int64; };
type C = class extends B { u: int64; };
fn main(): int64 {
    var c: C := new C();
    if (c is A) { PrintLn("1"); } else { PrintLn("0"); }
    if (c is B) { PrintLn("1"); } else { PrintLn("0"); }
    if (c is C) { PrintLn("1"); } else { PrintLn("0"); }
    return 0;
}' '1
1
1'

out "Kette ueber drei Stufen (ohne VMT, statisch)" 'import std.io;
type A = class { v: int64; };
type B = class extends A { w: int64; };
type C = class extends B { u: int64; };
fn main(): int64 {
    var c: C := new C();
    if (c is A) { PrintLn("1"); } else { PrintLn("0"); }
    if (c is B) { PrintLn("1"); } else { PrintLn("0"); }
    if (c is C) { PrintLn("1"); } else { PrintLn("0"); }
    return 0;
}' '1
1
1'

# null ist kein T — und darf beim Pruefen nicht dereferenziert werden.
out "null ist kein T und stuerzt nicht ab" 'import std.io;
type A = class { v: int64; };
fn main(): int64 {
    var a: A := null as A;
    if (a is A) { PrintLn("wahr"); } else { PrintLn("falsch"); }
    PrintLn("weiter");
    return 0;
}' 'falsch
weiter'

# Klasse gegen eingebauten Typ und umgekehrt.
out "Klasse is int64 und int64 is Klasse" 'import std.io;
type A = class { v: int64; };
fn main(): int64 {
    var a: A := new A();
    var x: int64 := 1;
    if (a is int64) { PrintLn("1"); } else { PrintLn("0"); }
    if (x is A)     { PrintLn("1"); } else { PrintLn("0"); }
    return 0;
}' '0
0'

# --- Der Empfaenger wird ausgewertet ------------------------------------
# Auch im statisch entschiedenen Fall: `f() is A` darf f nicht verschlucken.
out "Empfaenger wird ausgewertet" 'import std.io;
var n: int64 := 0;
fn zaehl(): int64 { n := n + 1; return 1; }
fn main(): int64 {
    if (zaehl() is int64) { PrintLn("1"); } else { PrintLn("0"); }
    PrintLn(IntToStr(n));
    return 0;
}' '1
1'

# --- Was nicht entscheidbar ist, wird gemeldet ---------------------------
# Der zweite Teil des Issues: ein frei erfundener Typname wurde kommentarlos
# als `false` beantwortet.
rejects "unbekannter Typname wird gemeldet" 'import std.io;
fn main(): int64 {
    var x: int64 := 1;
    if (x is ZzzUnbekannt) { PrintLn("wahr"); }
    return 0;
}' "unbekannter Typ in .is.-Ausdruck"

# --- Gegenproben: der Bestand bleibt unveraendert ------------------------
# Ein Bezeichner, der mit „is" beginnt, ist kein Operator — sonst haette die
# Aenderung am Typtest den Bestand zerlegt.
out "Bezeichner mit is-Praefix unveraendert" 'import std.io;
fn main(): int64 {
    var isOk: int64 := 3;
    var island: int64 := 4;
    PrintLn(IntToStr(isOk + island));
    return 0;
}' '7'

# NICHT geprueft: `x in a..b`. Der Ausdruck uebersetzt und stuerzt zur Laufzeit
# ab — mit dem Compiler VOR dieser Aenderung genauso (eigenes Issue). Ein Test,
# der an einem fremden offenen Defekt haengt, misst nicht mehr, was er soll.

out "as-Cast unveraendert" 'import std.io;
fn main(): int64 {
    var f: f64 := 2.75;
    PrintLn(IntToStr(f as int64));
    return 0;
}' '2'

out "virtuelle Dispatch unveraendert" 'import std.io;
type A = class { v: int64; virtual fn F(): int64 { return 1; } };
type B = class extends A { override fn F(): int64 { return 2; } };
fn main(): int64 {
    var b: B := new B();
    var a: A := b;
    PrintLn(IntToStr(a.F()));
    return 0;
}' '2'

# --- #3235: IR-Weg (arm64, riscv64, lyxos, wasm32, esp32) ---------------
# Der Repro aus dem Issue, woertlich. 101 = Ableitung trifft die Basis (100)
# und die eigene Klasse (1), nicht die unverwandte Ableitung TC (10).
out "Repro #3235: TB in TA, drei Pruefungen" 'import std.io;
type TA = class { a: int64; virtual fn Who(): int64 { return 1; } };
type TB = class extends TA { b: int64; override fn Who(): int64 { return 2; } };
type TC = class extends TA { c: int64; };
fn main(): int64 {
    var x: TA := new TB();
    var r: int64 := 0;
    if (x is TB) { r := r + 1; }
    if (x is TC) { r := r + 10; }
    if (x is TA) { r := r + 100; }
    PrintInt(r); Print("\n");
    return 0;
}' '101' '' 'lyxos wasm32'

# esp32 ist freistehend und hat KEINEN Allokator (#1848): `new` und damit jede
# Klasse ist dort nicht baubar. Gemessen wird also der Teil, der dort geht --
# `is` gegen eingebaute Typen, ohne Ausgabe, Ergebnis als Rueckgabe. Vorher
# brach schon dieser Ausdruck mit Knotenart 72 ab.
printf '%s\n' 'fn main(): int64 {
    var x: int64 := 1;
    var r: int64 := 0;
    if (x is int64) { r := r + 1; }
    if (x is pchar) { r := r + 10; }
    return r;
}' > "$TMP/esp.lyx"
if ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" --target=esp32 esp.lyx -o "$TMP/esp.bin" ) > "$TMP/esp.log" 2>&1; then
  echo "PASS is gegen eingebauten Typ uebersetzt auf esp32"; PASS=$((PASS+1))
else
  echo "FAIL is gegen eingebauten Typ auf esp32: $(tail -1 "$TMP/esp.log")"; FAIL=$((FAIL+1))
fi

# Modulgrenze, beide Richtungen: die Basis steht in der Unit, die Ableitung
# im Hauptmodul -- und umgekehrt. Die Kette laeuft ueber die Registry (#1998).
out "Modulgrenze: Ableitung im Hauptmodul, Basis in Unit" 'import std.io;
import isunit;
type MDer = class extends UBasis { override fn K(): int64 { return 3; } };
fn main(): int64 {
    var m: UBasis := new MDer();
    var u: UBasis := UMake();
    if (m is UBasis) { PrintLn("1"); } else { PrintLn("0"); }
    if (m is MDer)   { PrintLn("1"); } else { PrintLn("0"); }
    if (u is UDer)   { PrintLn("1"); } else { PrintLn("0"); }
    if (u is MDer)   { PrintLn("1"); } else { PrintLn("0"); }
    if (m is UDer)   { PrintLn("1"); } else { PrintLn("0"); }
    return 0;
}' '1
1
1
0
0' 'unit isunit;
pub type UBasis = class { u: int64; virtual fn K(): int64 { return 1; } };
pub type UDer = class extends UBasis { override fn K(): int64 { return 2; } };
pub fn UMake(): UBasis { return new UDer(); }'

# Der Empfaenger wird bei einer Klasse mit Laufzeitpruefung genau einmal
# ausgewertet (Zaehler), nicht nur im statischen Fall.
out "Empfaenger mit Zaehler, Klasse mit VMT" 'import std.io;
type A = class { v: int64; virtual fn K(): int64 { return 1; } };
type B = class extends A { override fn K(): int64 { return 2; } };
var n: int64 := 0;
fn mk(): A { n := n + 1; return new B(); }
fn main(): int64 {
    if (mk() is A) { PrintLn("1"); } else { PrintLn("0"); }
    PrintLn(IntToStr(n));
    return 0;
}' '1
1'

# Klasse OHNE Methode (struct-Layout, keine type-id): die statische Antwort
# gilt, der Empfaenger wird je Pruefung genau einmal ausgewertet, und eine
# null-Variable bleibt auch dann kein T, wenn der Typ statisch passt.
out "Statisch ohne VMT: Zaehler und null" 'import std.io;
type A = class { v: int64; };
type B = class extends A { w: int64; };
var n: int64 := 0;
fn mk(): B { n := n + 1; return new B(); }
fn main(): int64 {
    if (mk() is A) { PrintLn("1"); } else { PrintLn("0"); }
    if (mk() is B) { PrintLn("1"); } else { PrintLn("0"); }
    PrintLn(IntToStr(n));
    var nb: B := null as B;
    if (nb is A) { PrintLn("1"); } else { PrintLn("0"); }
    return 0;
}' '1
1
2
0'

# --- Die Empfaenger-Arten: dieselbe Aufzaehlung wie x86 (cg_staticTypeName) ---
# Jede Art einzeln, damit eine Luecke genau einen Fall meldet. Die Antwort
# steht fest; die Gegenseite (falsch) ist jeweils mit dabei.
KLASSEN='import std.io;
type A = class { v: int64; virtual fn K(): int64 { return 1; } };
type B = class extends A { w: int64; override fn K(): int64 { return 2; } virtual fn Selbst(): int64 { if (self is A) { return 1; } return 0; } };
type H = class { inner: A; };
con KC: int64 := 3;
var gA: A := new B();
fn num(): int64 { return 5; }
fn mkA(): A { return new B(); }'

out "Empfaenger: Ganzzahl-Literal" "$KLASSEN
fn main(): int64 { if (5 is int64) { PrintLn(\"1\"); } else { PrintLn(\"0\"); } return 0; }" '1'
out "Empfaenger: Zeichenketten-Literal" "$KLASSEN
fn main(): int64 { if (\"x\"c is pchar) { PrintLn(\"1\"); } else { PrintLn(\"0\"); } return 0; }" '1'
out "Empfaenger: Gleitkomma- und bool-Literal" "$KLASSEN
fn main(): int64 {
  if (1.5 is f64) { PrintLn(\"1\"); } else { PrintLn(\"0\"); }
  if (true is bool) { PrintLn(\"1\"); } else { PrintLn(\"0\"); }
  return 0;
}" '1
1' '' 'lyxos wasm32'
out "Empfaenger: Cast, Ganzzahl und Klasse" "$KLASSEN
fn main(): int64 {
  if ((7 as int64) is int64) { PrintLn(\"1\"); } else { PrintLn(\"0\"); }
  if ((new B() as A) is B) { PrintLn(\"1\"); } else { PrintLn(\"0\"); }
  return 0;
}" '1
1'
out "Empfaenger: new, lokal und global" "$KLASSEN
fn main(): int64 {
  if (new B() is A) { PrintLn(\"1\"); } else { PrintLn(\"0\"); }
  var b: B := new B();
  if (b is A) { PrintLn(\"1\"); } else { PrintLn(\"0\"); }
  if (gA is B) { PrintLn(\"1\"); } else { PrintLn(\"0\"); }
  return 0;
}" '1
1
1'
out "Empfaenger: self in einer Methode" "$KLASSEN
fn main(): int64 { var b: B := new B(); PrintLn(IntToStr(b.Selbst())); return 0; }" '1'
out "Empfaenger: Konstante und Ganzzahl-Aufruf" "$KLASSEN
fn main(): int64 {
  if (KC is int64) { PrintLn(\"1\"); } else { PrintLn(\"0\"); }
  if (num() is int64) { PrintLn(\"1\"); } else { PrintLn(\"0\"); }
  return 0;
}" '1
1'
out "Empfaenger: Feld und Aufruf mit Klassenergebnis" "$KLASSEN
fn main(): int64 {
  var h: H := new H();
  h.inner := new B();
  if (h.inner is B) { PrintLn(\"1\"); } else { PrintLn(\"0\"); }
  if (mkA() is B) { PrintLn(\"1\"); } else { PrintLn(\"0\"); }
  return 0;
}" '1
1'

# Nicht bestimmbar: gemeldet auf allen Zielen, mit derselben Meldung wie x86.
rejects "Empfaenger: Binop ist nicht bestimmbar" "$KLASSEN
fn main(): int64 { if ((1 + 2) is int64) { PrintLn(\"1\"); } return 0; }" "statischer Typ des Ausdrucks vor .is. ist nicht bestimmbar"
rejects "Empfaenger: null-Literal ist nicht bestimmbar" "$KLASSEN
fn main(): int64 { if (null is A) { PrintLn(\"1\"); } return 0; }" "statischer Typ des Ausdrucks vor .is. ist nicht bestimmbar"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
