#!/usr/bin/env bash
# tests/sema_typname_3813_test.sh -- #3813: ein unbekannter Typname wird an JEDER
# Typposition gemeldet (Feld, Modulvariable, Cast, new), nicht nur bei lokaler
# Variable, Parameter und Rueckgabe. Beide Seiten: bekannte Namen (auch spaeter
# deklarierte, importierte, Typparameter, Aliase) uebersetzen weiter.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
# lehnt <name> <muster>: Quelle auf stdin, rc != 0 und Meldung mit Muster
lehnt() { cat > "$T/$1.lyx"; if (cd "$T" && "$LYXC" --std-path="$ROOT" $1.lyx -o $1.bin) >"$T/$1.log" 2>&1; then nok "$1: angenommen"
  elif grep -q "$2" "$T/$1.log"; then ok "$1: abgewiesen"; else nok "$1: falsche Meldung: $(grep -m1 error "$T/$1.log")"; fi; }
nimmt() { cat > "$T/$1.lyx"; if (cd "$T" && "$LYXC" --std-path="$ROOT" -I . $1.lyx -o $1.bin) >"$T/$1.log" 2>&1; then ok "$1: uebersetzt"
  else nok "$1: abgewiesen: $(grep -m1 error "$T/$1.log")"; fi; }

lehnt feld "unknown type 'gibtsnicht'" <<'E'
type S = struct { a: gibtsnicht; };
fn main(): int64 { return 0; }
E
lehnt feld_array "unknown type 'gibtsnicht'" <<'E'
type S = struct { a: gibtsnicht[4]; };
fn main(): int64 { return 0; }
E
lehnt klasse_feld "unknown type 'gibtsnicht'" <<'E'
type K = class { a: gibtsnicht; fn M(): int64 { return 0; } };
fn main(): int64 { return 0; }
E
lehnt modulvar "unknown type 'gibtsnicht'" <<'E'
var g: gibtsnicht := 1;
fn main(): int64 { return 0; }
E
lehnt cast "unknown type in cast 'gibtsnicht'" <<'E'
fn main(): int64 { var x: int64 := (1 as gibtsnicht) as int64; return x; }
E
lehnt neu "unknown class in new 'Nix'" <<'E'
fn main(): int64 { var p := new Nix(); return 0; }
E

printf 'unit u3813;\npub type PT = struct { x: int64; };\npub type KK = class { v: int64; fn Get(): int64 { return self.v; } };\n' > "$T/u3813.lyx"
nimmt gut <<'E'
import u3813;
type Spaeter = struct { w: Spaeter2; n: ^Spaeter2; a: Spaeter2[2]; };
type Spaeter2 = struct { x: int64; };
type Al = int64;
enum Farbe { Rot, Gruen }
type Holder = struct { p: PT; k: KK; f: Farbe; d: Al; q: pchar; };
var gs: Spaeter2;
var gp: PT;
var ge: Farbe;
type Box<T> = class { v: T; fn Get(): T { return self.v; } };
type Sp = class { fn M(): int64 { var k: KK := new KK(); return (k as KK).Get(); } };
var gb: Box<int64>;
fn g<T>(a: T): T { var x: T := a as T; return x; }
fn main(): int64 { var k: KK := new KK(); var s: Sp := new Sp(); var y: int64 := (7 as Al) + (Farbe.Gruen as int64); return y - 8; }
E
# new ohne Klassennamen im Wortsinn: eingebaute Typen (`new int64[n]`) und Typargumente
# (`new Box<T>()` in einer generischen Funktion) sind keine unbekannten Klassen.
nimmt new_ausnahmen <<'E'
type Box<T> = class { v: T; };
fn f<T>(x: T): T { var b: Box<T> := new Box<T>(); b.v := x; return b.v; }
fn main(): int64 { var a: int64[] := new int64[3]; return f<int64>(0); }
E
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
