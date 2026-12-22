#!/usr/bin/env bash
# tests/sema_typidentitaet_3819_test.sh -- #3819: die Identitaet benannter Typen (Struct, Enum,
# Klasse) geht nicht mehr verloren bei: Indexausdruck f(a[0]) (Variable und Feld), `return a`,
# Aufruf ueber Funktionszeiger-Variable (auch Stelligkeit und Skalartyp), und ueber die
# Unit-Grenze (importierte Funktion: Parameter und Aufrufergebnis).
# Gegenseite: gleicher Typ, Vererbung und `as`-Cast bleiben zulaessig.
# Nicht Teil: `a as B` (der Cast ist die ausdrueckliche Umwandlung, wie in _userIdentMismatch).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
S='type A = struct { x: int64; };
type B = struct { x: int64; };
'
printf 'unit u3819;\npub type A = struct { x: int64; };\npub type B = struct { x: int64; };\npub fn f(b: B): void { }\npub fn mk(): A { var a: A; return a; }\n' > "$T/u3819.lyx"
lehnt() { cat > "$T/$1.lyx"; if (cd "$T" && "$LYXC" --std-path="$ROOT" -I . $1.lyx -o $1.bin) >"$T/$1.log" 2>&1; then nok "$1: angenommen"
  elif grep -q "$2" "$T/$1.log"; then ok "$1: abgewiesen"; else nok "$1: falsche Meldung: $(grep -m1 error "$T/$1.log")"; fi; }
nimmt() { cat > "$T/$1.lyx"; if (cd "$T" && "$LYXC" --std-path="$ROOT" -I . $1.lyx -o $1.bin) >"$T/$1.log" 2>&1; then ok "$1: uebersetzt"
  else nok "$1: abgewiesen: $(grep -m1 error "$T/$1.log")"; fi; }
M="anderer benannter Typ"
lehnt index "$M" <<E
${S}fn f(b: B): void { }
fn main(): int64 { var a: A[2]; f(a[0]); return 0; }
E
lehnt index_feld "$M" <<E
${S}type W = struct { a: A[2]; };
fn f(b: B): void { }
fn main(): int64 { var w: W; f(w.a[0]); return 0; }
E
lehnt rueckgabe "$M" <<E
${S}fn g(): B { var a: A; return a; }
fn main(): int64 { return 0; }
E
lehnt fnptr "$M" <<E
${S}fn f(b: B): void { }
fn main(): int64 { var h: fn(B): void := f; var a: A; h(a); return 0; }
E
lehnt fnptr_param "$M" <<E
${S}fn f(b: B): void { }
fn ruf(h: fn(B): void): void { var a: A; h(a); }
fn main(): int64 { return 0; }
E
lehnt fnptr_anzahl "falsche Argument-Anzahl" <<'E'
fn f(x: int64): void { }
fn main(): int64 { var h: fn(int64): void := f; h(1, 2); return 0; }
E
lehnt fnptr_skalar "erwartet" <<'E'
fn f(x: int64): void { }
fn main(): int64 { var h: fn(int64): void := f; h("abc"c); return 0; }
E
lehnt import_arg "$M" <<'E'
import u3819;
fn main(): int64 { var a: A; f(a); return 0; }
E
lehnt import_ergebnis "$M" <<'E'
import u3819;
fn main(): int64 { f(mk()); return 0; }
E
nimmt gleicher_typ <<E
${S}fn f(b: B): void { }
fn g(): B { var b: B; return b; }
type W = struct { a: B[2]; };
fn main(): int64 { var b: B[2]; f(b[0]); var w: W; f(w.a[1]); var h: fn(B): void := f; var c: B; h(c); f(g()); return 0; }
E
nimmt cast_bleibt <<E
${S}fn f(b: B): void { }
fn g(): B { var a: A; return a as B; }
fn main(): int64 { var a: A; f(a as B); var a2: A[2]; f(a2[0] as B); return 0; }
E
nimmt vererbung <<'E'
type Basis = class { v: int64; fn Get(): int64 { return self.v; } };
type Kind = class extends Basis { w: int64; };
fn nimm(b: Basis): int64 { return b.Get(); }
fn mach(): Basis { var k: Kind := new Kind(); return k; }
fn main(): int64 { var k: Kind := new Kind(); var h: fn(Basis): int64 := nimm; var ks: Kind[2]; return nimm(k) + h(k) + nimm(ks[0]) + nimm(mach()); }
E
nimmt import_gleich <<'E'
import u3819;
fn main(): int64 { var b: B; f(b); var a: A; var a2: A := mk(); return 0; }
E
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
