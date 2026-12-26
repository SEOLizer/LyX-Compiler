#!/usr/bin/env bash
# tests/speicherregionen_ro_4021_test.sh -- ro-Region (#4021): globale Skalare mit konstantem
# Anfangswert, Zuweisung = Compilerfehler, auf x86-64 zusaetzlich mprotect beim Start.
# Seit #4021 auch arm64/riscv64.
# Gemessen wird die WIRKUNG: Lesen liefert den Wert; poke ueber die Adresse faultet (rc 139),
# derselbe poke auf eine rw-Region gelingt; Nachbarvariablen vor und hinter der Region bleiben
# schreibbar (Regionsgroesse kein Vielfaches von 4096); @capabilities-Programm startet.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
printf 'region ROM size=100 ro\nregion RAM size=100 rw\n' > "$TMP/p.txt"

# bau NAME ZIEL QUELLE [SCHALTER...]
bau() {
  local n="$1" z="$2" q="$3"; shift 3
  printf '%s\n' "$q" > "$TMP/$n.lyx"
  "$LYXC" --std-path="$ROOT" -I "$TMP" --speicherprofil="$TMP/p.txt" --target="$z" "$@" "$TMP/$n.lyx" -o "$TMP/$n" >"$TMP/$n.err" 2>&1
}
nein() { # NAME QUELLE MELDUNG [SCHALTER...]
  local n="$1" q="$2" m="$3"; shift 3
  rm -f "$TMP/$n"
  if bau "$n" linux "$q" "$@"; then no "$n" "ohne Fehler"; return; fi
  grep -q -- "$m" "$TMP/$n.err" && ok "$n" || no "$n" "keine Meldung '$m': $(grep -h error "$TMP/$n.err" | head -1)"
}

LESEN='import src.std.io;
con K: int64 := 6;
var davor: int64 := 1;
var a: int64 region ROM := -5;
var b: f64 region ROM := 2.5;
var c: bool region ROM := true;
var d: int64 region ROM := K * 7;
var dahinter: int64 := 2;
var r: int64 region RAM := 3;
fn main(): int64 {
  davor := 11; dahinter := 12; r := 13;
  poke64(@r, peek64(@r) + 1);
  PrintLn(a); PrintLn(b == 2.5); PrintLn(c); PrintLn(d);
  PrintLn(davor + dahinter); PrintLn(r);
  return 0;
}'
SOLL="-5 true true 42 23 14"
for z in "linux env" "linux-arm64 ${QEMU_ARM64:-qemu-fehlt}" "linux-riscv64 ${QEMU_RISCV64:-qemu-fehlt}"; do
  set -- $z
  [ "$2" = qemu-fehlt ] && { echo "SKIP lesen.$1"; continue; }
  if ! bau "l_$1" "$1" "$LESEN"; then no "lesen.$1" "$(grep -h error "$TMP/l_$1.err" | head -1)"; continue; fi
  got="$("$2" "$TMP/l_$1" 2>/dev/null | tr '\n' ' ')"
  [ "$got" = "$SOLL " ] && ok "lesen.$1" || no "lesen.$1" "got='$got'"
done

# poke ueber die Adresse: ro faultet (x86-64), rw nicht.
poke() { # NAME VAR ERWARTETER_RC
  if ! bau "$1" linux "var a: int64 region ROM := 1;
var r: int64 region RAM := 1;
fn main(): int64 { poke64(@$2, 2); return peek64(@$2); }"; then no "$1" "$(grep -h error "$TMP/$1.err" | head -1)"; return; fi
  ( ulimit -c 0; "$TMP/$1" ) 2>/dev/null; rc=$?
  [ $rc = $3 ] && ok "$1" || no "$1" "rc=$rc soll $3"
}
poke poke.ro a 139
poke poke.rw r 2

# arm64/riscv64 (mprotect in main): ro faultet, rw nicht; Nachbarn davor/dahinter schreibbar.
for z in "linux-arm64 ${QEMU_ARM64:-}" "linux-riscv64 ${QEMU_RISCV64:-}"; do
  set -- $z
  [ -z "${2:-}" ] && { echo "SKIP poke.$1"; continue; }
  for fall in "ro a 139" "rw r 2" "nachbar n 9"; do
    read -r name var soll <<<"$fall"
    if ! bau "p$name$1" "$1" "var vor: int64 := 7;
var a: int64 region ROM := 1;
var r: int64 region RAM := 1;
var n: int64 := 1;
fn main(): int64 { vor := 7; poke64(@$var, 2); var e: int64 := peek64(@$var); if ($var == n && vor == 7) { return 9; } return e; }"; then
      no "poke.$name.$1" "$(grep -h error "$TMP/p$name$1.err" | head -1)"; continue; fi
    ( ulimit -c 0; "$2" "$TMP/p$name$1" ) 2>/dev/null; rc=$?
    [ $rc = $soll ] && ok "poke.$name.$1" || no "poke.$name.$1" "rc=$rc soll $soll"
  done
done

nein zuweisung 'var a: int64 region ROM := 1;
fn main(): int64 { a := 2; return a; }' "schreibgeschuetzt (ro), Zuweisung"
nein zuweisung.asm-out 'var a: int64 region ROM := 1;
fn main(): int64 { asm { "rdtsc" : out("rax", a) } return 0; }' "schreibgeschuetzt (ro)"
nein zuweisung.inkrement 'var a: int64 region ROM := 1;
fn main(): int64 { a++; return 0; }' "schreibgeschuetzt (ro)"
nein zuweisung.verbund 'var a: int64 region ROM := 1;
fn main(): int64 { a += 2; return a; }' "schreibgeschuetzt (ro)"
nein zuweisung.innen 'var a: int64 region ROM := 1;
fn main(): int64 { fn f() { a := 4; } f(); return a; }' "schreibgeschuetzt (ro)"
nein zuweisung.defer 'var a: int64 region ROM := 1;
fn main(): int64 { defer { a := 4; } return a; }' "schreibgeschuetzt (ro)"
printf 'unit u;\npub var a: int64 region ROM := 1;\n' > "$TMP/u.lyx"
nein zuweisung.unit 'import u;
fn main(): int64 { a := 2; return a; }' "schreibgeschuetzt (ro)"
nein ohne-anfangswert 'var a: int64 region ROM;
fn main(): int64 { return a; }' "konstanten Anfangswert"
nein laufzeit-anfangswert 'fn w(): int64 { return 1; }
var a: int64 region ROM := w();
fn main(): int64 { return a; }' "konstanten Anfangswert"
nein redundant '@redundant var a: int64 region ROM := 1;
fn main(): int64 { return a; }' "@redundant in einer ro-Region"
nein obj 'var a: int64 region ROM := 1;
fn main(): int64 { return a; }' "brauchen ein Linux-Programm" --emit=obj

for z in linux-arm64; do
  if bau "obj_$z" "$z" 'var a: int64 region ROM := 1;
fn main(): int64 { return a; }' --emit=obj; then no "obj.$z" "ohne Fehler"
  else grep -q "brauchen ein Linux-Programm" "$TMP/obj_$z.err" && ok "obj.$z" || no "obj.$z" "$(grep -h error "$TMP/obj_$z.err" | head -1)"; fi
done

# mprotect am Anfang von main darf argc/argv nicht zerstoeren.
if bau argv linux 'var a: int64 region ROM := 1;
fn main(argc: int64, argv: int64): int64 { return argc * 10 + a + (peek8(peek64(argv)) > 0) as int64; }'; then
  "$TMP/argv" x y; rc=$?
  [ $rc = 32 ] && ok argv || no argv "rc=$rc soll 32"
else no argv "$(grep -h error "$TMP/argv.err" | head -1)"; fi

# Filter: mprotect laeuft VOR seccomp, das Programm startet und liest.
if bau caps linux 'import src.std.io;
var a: int64 region ROM := 9;
@capabilities([system.exit])
fn main(): int64 { PrintLn(a); return 0; }'; then
  got="$("$TMP/caps" 2>/dev/null)"; rc=$?
  [ "$got" = 9 ] && ok caps || no caps "got='$got' rc=$rc"
else no caps "$(grep -h error "$TMP/caps.err" | head -1)"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
