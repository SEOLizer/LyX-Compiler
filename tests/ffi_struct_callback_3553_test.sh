#!/usr/bin/env bash
# tests/ffi_struct_callback_3553_test.sh — #3553: C ruft eine Lyx-Funktion mit
# Struct nach Wert (Parameter und Rueckgabe) ueber die C-ABI-Huelle (x86-64 SysV
# und win64). C prueft, was ankommt und was zurueckkommt. Die Matrix deckt die
# sechs Grundformen; hier stehen 3 Byte, 12 Byte aus float, int32+float,
# verschachtelt (Rueckgabe ohne verdeckten Lyx-Zeiger), @packed, Stapelfaelle
# und MEMORY-Rueckgabe.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
export LYXC
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT

cat > "$T/c.c" <<'EOC'
#ifdef _WIN32
#define API __declspec(dllexport)
int _fltused = 0;
#else
#define API
#endif
typedef struct { signed char a, b, c; } T3;
typedef struct { float a, b, c; } F3;
typedef struct { int a; float b; } IF;
typedef struct { T3 t; int y; } N;
typedef struct __attribute__((packed)) { signed char a; long long b; } P;
typedef struct { long long a, b, c; } B;
typedef struct { double d; long long i; } DI;
typedef long long ll;
API ll r_t3(ll (*g)(T3, ll)) { T3 s = { 1, 2, 3 }; return g(s, 7); }
API ll r_f3(ll (*g)(F3, ll)) { F3 s = { 1.25f, 2.5f, 3.75f }; return g(s, 7); }
API ll r_if(ll (*g)(ll, IF)) { IF s = { 5, 2.25f }; return g(3, s); }
API ll r_n(ll (*g)(N)) { N s = { { 1, 2, 3 }, 9 }; return g(s); }
API ll r_p(ll (*g)(P, ll)) { P s = { 3, 45 }; return g(s, 6); }
API ll r_st(ll (*g)(ll, ll, ll, ll, ll, ll, DI, double, float, B, ll)) {
  DI d = { 1.75, 3 }; B b = { 1, 2, 3 }; return g(1, 1, 1, 1, 1, 1, d, 2.25, 0.5f, b, 4); }
API ll r_mkt3(T3 (*g)(ll)) { T3 r = g(5); return r.a + 10*r.b + 100*r.c; }
API ll r_mkf3(F3 (*g)(float)) { F3 r = g(1.25f); return (ll)(r.a*4) + 100*(ll)(r.b*4) + 10000*(ll)(r.c*4); }
API ll r_mkn(N (*g)(ll)) { N r = g(8); return r.t.a + 10*r.t.b + 100*r.t.c + 1000*(ll)r.y; }
API ll r_mkdi(DI (*g)(double, ll)) { DI r = g(1.25, 77); return (ll)(r.d*4) + 100*r.i; }
API ll r_mkb(B (*g)(ll, ll, ll, ll, ll, ll, ll)) { B r = g(1,2,3,4,5,6,7); return r.a + 100*r.b + 10000*r.c; }
EOC

cat > "$T/t.lyx" <<'EOL'
import std.io;
type T3 = struct { a: int8; b: int8; c: int8; };
type F3 = struct { a: f32; b: f32; c: f32; };
type IF = struct { a: int32; b: f32; };
type N = struct { t: T3; y: int32; };
@packed
type P = struct { a: int8; b: int64; };
type B = struct { a: int64; b: int64; c: int64; };
type DI = struct { d: f64; i: int64; };

fn kt3(s: T3, x: int64): int64 { return s.a + 10 * s.b + 100 * s.c + 1000 * x; }
fn kf3(s: F3, x: int64): int64 { return ((s.a * 4.0) as int64) + 100 * ((s.b * 4.0) as int64) + 10000 * ((s.c * 4.0) as int64) + 1000000 * x; }
fn kif(x: int64, s: IF): int64 { return x + 10 * s.a + 1000 * ((s.b * 4.0) as int64); }
fn kn(s: N): int64 { return s.t.a + 10 * s.t.b + 100 * s.t.c + 1000 * s.y; }
fn kp(s: P, x: int64): int64 { return s.a + 10 * s.b + 10000 * x; }
fn kst(a: int64, b: int64, c: int64, d: int64, e: int64, f: int64, s: DI, g: f64, h: f32, t: B, z: int64): int64 {
  return a + 2 * b + 3 * c + 4 * d + 5 * e + 6 * f + 100 * ((s.d * 4.0) as int64) + 1000 * s.i + 10000 * ((g * 4.0) as int64)
    + 100000 * ((h * 4.0) as int64) + 1000000 * t.a + 10000000 * t.b + 100000000 * t.c + 1000000000 * z;
}
fn kmkt3(a: int64): T3 { var r: T3; r.a := a; r.b := a + 1; r.c := a + 2; return r; }
fn kmkf3(a: f32): F3 { var r: F3; r.a := a; r.b := a + 1.0; r.c := a + 2.0; return r; }
fn kmkn(a: int64): N { var r: N; r.t.a := 1; r.t.b := 2; r.t.c := 3; r.y := a; return r; }
fn kmkdi(d: f64, i: int64): DI { var r: DI; r.d := d; r.i := i; return r; }
fn kmkb(a: int64, b: int64, c: int64, d: int64, e: int64, f: int64, g: int64): B { var r: B; r.a := a + b; r.b := c + d; r.c := e + f + g; return r; }

@cap(system.ffi)
extern fn r_t3(g: fn(T3, int64): int64): int64 link "LIB";
@cap(system.ffi)
extern fn r_f3(g: fn(F3, int64): int64): int64 link "LIB";
@cap(system.ffi)
extern fn r_if(g: fn(int64, IF): int64): int64 link "LIB";
@cap(system.ffi)
extern fn r_n(g: fn(N): int64): int64 link "LIB";
@cap(system.ffi)
extern fn r_p(g: fn(P, int64): int64): int64 link "LIB";
@cap(system.ffi)
extern fn r_st(g: fn(int64, int64, int64, int64, int64, int64, DI, f64, f32, B, int64): int64): int64 link "LIB";
@cap(system.ffi)
extern fn r_mkt3(g: fn(int64): T3): int64 link "LIB";
@cap(system.ffi)
extern fn r_mkf3(g: fn(f32): F3): int64 link "LIB";
@cap(system.ffi)
extern fn r_mkn(g: fn(int64): N): int64 link "LIB";
@cap(system.ffi)
extern fn r_mkdi(g: fn(f64, int64): DI): int64 link "LIB";
@cap(system.ffi)
extern fn r_mkb(g: fn(int64, int64, int64, int64, int64, int64, int64): B): int64 link "LIB";

fn main(): int64 {
  PrintInt(r_t3(kt3)); PrintLn("");
  PrintInt(r_f3(kf3)); PrintLn("");
  PrintInt(r_if(kif)); PrintLn("");
  PrintInt(r_n(kn)); PrintLn("");
  PrintInt(r_p(kp)); PrintLn("");
  PrintInt(r_st(kst)); PrintLn("");
  PrintInt(r_mkt3(kmkt3)); PrintLn("");
  PrintInt(r_mkf3(kmkf3)); PrintLn("");
  PrintInt(r_mkn(kmkn)); PrintLn("");
  PrintInt(r_mkdi(kmkdi)); PrintLn("");
  PrintInt(r_mkb(kmkb)); PrintLn("");
  return 0;
}
EOL
erwartet="$(printf '%s\n' 7321 7151005 9053 9321 60453 \
  $((21 + 700 + 3000 + 90000 + 200000 + 1000000 + 20000000 + 300000000 + 4000000000)) \
  765 130905 8321 7705 $((3 + 700 + 180000)))"

lauf() { # ziel
  local aus
  if [ "$1" = x86 ]; then
    sed "s/\"LIB\"/\".\/libc3553.so\"/" "$T/t.lyx" > "$T/x.lyx"
    gcc -shared -fPIC -O1 -w "$T/c.c" -o "$T/libc3553.so" || { nok "x86: C baut nicht"; return; }
    (cd "$T" && "$LYXC" --std-path="$ROOT" x.lyx -o x86) >"$T/x86.log" 2>&1 || { nok "x86 uebersetzt nicht: $(grep -m1 error "$T/x86.log")"; return; }
    aus="$(cd "$T" && timeout 60 ./x86 2>&1)"
  else
    sed "s/\"LIB\"/\"c3553.dll\"/" "$T/t.lyx" > "$T/w.lyx"
    "$CLANG" --target=x86_64-pc-windows-msvc -ffreestanding -fno-builtin -O1 -w -c "$T/c.c" -o "$T/c.obj" &&
      "$WINLD" /dll /noentry /nodefaultlib "/out:$T/c3553.dll" "$T/c.obj" >/dev/null || { nok "win64: C baut nicht"; return; }
    (cd "$T" && "$LYXC" --target=win64 --std-path="$ROOT" w.lyx -o w.exe) >"$T/w.log" 2>&1 || { nok "win64 uebersetzt nicht: $(grep -m1 error "$T/w.log")"; return; }
    aus="$(cd "$T" && WINEDEBUG=-all WINEDLLOVERRIDES=winedbg.exe=d timeout 100 "$WINE" w.exe 2>/dev/null | tr -d '\r')"
  fi
  if [ "$aus" = "$erwartet" ]; then ok "$1: alle Werte wie in C"
  else nok "$1: $(diff <(echo "$erwartet") <(echo "$aus") | tr '\n' ' ' | head -c 300)"; fi
}

lauf x86
CLANG="$(command -v clang || command -v clang-21 || command -v clang-20 || command -v clang-19 || command -v clang-18)"
WINLD="$(command -v lld-link || true)"
if [ -z "$WINLD" ] && command -v rustc >/dev/null; then
  WINLD="$(ls "$(rustc --print sysroot)"/lib/rustlib/*/bin/gcc-ld/lld-link 2>/dev/null | head -1)"
fi
WINE="$(command -v wine64 || command -v wine)"
if [ -n "$CLANG" ] && [ -n "$WINLD" ] && [ -n "$WINE" ]; then lauf win64
else echo "SKIP win64 NICHT GEMESSEN: clang, lld-link oder wine fehlt"; fi


echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
