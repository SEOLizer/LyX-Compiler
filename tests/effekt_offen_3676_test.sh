#!/usr/bin/env bash
# tests/effekt_offen_3676_test.sh -- #3676: indirekte und dynamische Ziele sind
# UNPROVEN mit Herkunft; der direkte Gegenfall ist PASS.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cd "$TMP" || exit 1

fall() { # NAME PASS|UNPROVEN [Grund]  -- Quelle von stdin
  cat > "$1.lyx"
  timeout 120 "$LYXC" "$1.lyx" --std-path="$ROOT" --effects -o "$1" > "$1.eff" 2>&1
  if grep -q "^Effektergebnis: $2\$" "$1.eff" && { [ -z "$3" ] || grep -q "UNPROVEN $3" "$1.eff"; }; then
    echo "PASS $1: $2 ${3:-}"
  else echo "FAIL $1: erwartet $2 ${3:-}: $(grep -E 'UNPROVEN|Effekt|error' "$1.eff" | head -5)"; FAIL=1; fi
}

fall zeiger_nein UNPROVEN "Aufruf ueber Funktionszeiger/Callback 'f'" <<'LYX'
fn eins(): int64 { return 1; }
fn main(): int64 { var f: fn(): int64 := eins; return f(); }
LYX
fall zeiger_ja PASS <<'LYX'
fn eins(): int64 { return 1; }
fn main(): int64 { return eins(); }
LYX
fall callback_nein UNPROVEN "Aufruf ueber Funktionszeiger/Callback 'cb'" <<'LYX'
fn eins(): int64 { return 1; }
fn starte(cb: fn(): int64): int64 { return cb(); }
fn main(): int64 { return starte(eins); }
LYX
fall feld_nein UNPROVEN "Aufruf ueber Funktionszeiger/Callback 'tu'" <<'LYX'
type S = struct { tu: fn(): int64; };
fn eins(): int64 { return 1; }
fn main(): int64 { var s: S; s.tu := eins; return s.tu(); }
LYX
fall tabelle_nein UNPROVEN "Aufruf ueber berechneten Zeiger" <<'LYX'
fn eins(): int64 { return 1; }
fn main(): int64 { var t: fn(): int64[2]; t[0] := eins; return t[0](); }
LYX
fall virtuell_nein UNPROVEN "virtueller oder Interface-Aufruf 'w'" <<'LYX'
type A = class { virtual fn w(): int64 { return 1; } };
type B = class extends A { override fn w(): int64 { return 2; } };
fn main(): int64 { var a: A := new B(); var r: int64 := a.w(); dispose a; return r; }
LYX
fall methode_ja PASS <<'LYX'
type A = class { fn w(): int64 { return 1; } };
fn main(): int64 { var a: A := new A(); var r: int64 := a.w(); dispose a; return r; }
LYX
fall interface_nein UNPROVEN "virtueller oder Interface-Aufruf 'w'" <<'LYX'
type I = interface { fn w(): int64; };
type A = class implements I { fn w(): int64 { return 1; } };
fn tu(i: I): int64 { return i.w(); }
fn main(): int64 { var a: A := new A(); return tu(a); }
LYX
fall extern_nein UNPROVEN "extern-Aufruf (FFI) 'getpid'" <<'LYX'
@cap(system.exit)
extern fn getpid(): int32 link "libc.so.6";
fn main(): int64 { return getpid() as int64; }
LYX
fall asm_nein UNPROVEN "Inline-Assembler" <<'LYX'
fn main(): int64 { asm { "nop" } return 0; }
LYX
fall jit_nein UNPROVEN "Builtin ohne bestimmten Effekt (JIT/W+X, ioctl, ...) 'mmap'" <<'LYX'
fn main(): int64 { var p: int64 := mmap(0, 4096, 7, 34, 0 - 1, 0); return 0; }
LYX
fall jit_ja PASS <<'LYX'
fn main(): int64 { var p: int64 := mmap(0, 4096, 3, 34, 0 - 1, 0); return 0; }
LYX
exit $FAIL
