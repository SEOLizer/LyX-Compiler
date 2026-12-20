#!/usr/bin/env bash
# tests/ffi_struct_3551_test.sh — #3551: Struct nach Wert an `extern fn` (x86-64
# SysV und win64) gegen eine C-Gegenstelle. Die Matrix (abi_matrix_test.sh, make
# abi-matrix) deckt die sechs Grundformen; hier stehen die Formen daneben: Rest-
# Achtbyte von 3 Byte, drei float (12 Byte), int32+float im selben Achtbyte,
# verschachtelt inline, Feld-Array, @packed (SysV: MEMORY), Stapelfaelle, MEMORY-
# Rueckgabe mit vollen Registern, Rueckgabe direkt weitergereicht. Dazu die
# lauten Ablehnungen (Typalias, Struct mit Methode, Layout `struct R {}`).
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
typedef struct { float v[3]; short k; } AR;
typedef struct __attribute__((packed)) { signed char a; long long b; } P;
typedef struct { long long a, b, c; } B;
typedef struct { double d; long long i; } DI;
typedef long long ll;
API ll t3(T3 s, ll x) { return s.a + 10*s.b + 100*s.c + 1000*x; }
API ll f3(F3 s, ll x) { return (ll)(s.a*4) + 100*(ll)(s.b*4) + 10000*(ll)(s.c*4) + 1000000*x; }
API ll ifx(ll x, IF s) { return x + 10*(ll)s.a + 1000*(ll)(s.b*4); }
API ll nn(N s) { return s.t.a + 10*s.t.b + 100*s.t.c + 1000*(ll)s.y; }
API ll ar(AR s) { return (ll)(s.v[0]*4) + 100*(ll)(s.v[1]*4) + 10000*(ll)(s.v[2]*4) + 1000000*(ll)s.k; }
API ll pk(P s, ll x) { return s.a + 10*s.b + 10000*x; }
API ll st(ll a, ll b, ll c, ll d, ll e, ll f, DI s, double g, float h, B t, ll z) {
  return a+2*b+3*c+4*d+5*e+6*f + 100*(ll)(s.d*4) + 1000*s.i + 10000*(ll)(g*4) + 100000*(ll)(h*4)
         + 1000000*t.a + 10000000*t.b + 100000000*t.c + 1000000000*z; }
API B mkb(ll a, ll b, ll c, ll d, ll e, ll f) { B r = { a+b, c+d, e+f }; return r; }
API ll sumb(B s) { return s.a + 100*s.b + 10000*s.c; }
API T3 mk3(int a) { T3 r = { (signed char)a, (signed char)(a+1), (signed char)(a+2) }; return r; }
API F3 mkf(float a) { F3 r = { a, a+1, a+2 }; return r; }
API N mkn(int a) { N r = { { 1, 2, 3 }, a }; return r; }
API DI mkdi(double d, ll i) { DI r = { d, i }; return r; }
EOC

cat > "$T/t.lyx" <<'EOL'
import std.io;
type T3 = struct { a: int8; b: int8; c: int8; };
type F3 = struct { a: f32; b: f32; c: f32; };
type IF = struct { a: int32; b: f32; };
type N = struct { t: T3; y: int32; };
type AR = struct { v: [3]f32; k: int16; };
@packed
type P = struct { a: int8; b: int64; };
type B = struct { a: int64; b: int64; c: int64; };
type DI = struct { d: f64; i: int64; };
@cap(system.ffi)
extern fn t3(s: T3, x: int64): int64 link "LIB";
@cap(system.ffi)
extern fn f3(s: F3, x: int64): int64 link "LIB";
@cap(system.ffi)
extern fn ifx(x: int64, s: IF): int64 link "LIB";
@cap(system.ffi)
extern fn nn(s: N): int64 link "LIB";
@cap(system.ffi)
extern fn ar(s: AR): int64 link "LIB";
@cap(system.ffi)
extern fn pk(s: P, x: int64): int64 link "LIB";
@cap(system.ffi)
extern fn st(a: int64, b: int64, c: int64, d: int64, e: int64, f: int64, s: DI, g: f64, h: f32, t: B, z: int64): int64 link "LIB";
@cap(system.ffi)
extern fn mkb(a: int64, b: int64, c: int64, d: int64, e: int64, f: int64): B link "LIB";
@cap(system.ffi)
extern fn sumb(s: B): int64 link "LIB";
@cap(system.ffi)
extern fn mk3(a: int32): T3 link "LIB";
@cap(system.ffi)
extern fn mkf(a: f32): F3 link "LIB";
@cap(system.ffi)
extern fn mkn(a: int32): N link "LIB";
@cap(system.ffi)
extern fn mkdi(d: f64, i: int64): DI link "LIB";

fn weiter(): B { return mkb(1, 2, 3, 4, 5, 6); }

fn main(): int64 {
  var s: T3; s.a := 1; s.b := 2; s.c := 3;
  PrintInt(t3(s, 7)); PrintLn("");
  var f: F3; f.a := 1.25; f.b := 2.5; f.c := 3.75;
  PrintInt(f3(f, 7)); PrintLn("");
  var q: IF; q.a := 5; q.b := 2.25;
  PrintInt(ifx(3, q)); PrintLn("");
  var n: N; n.t := s; n.y := 9;
  PrintInt(nn(n)); PrintLn("");
  var a: AR; a.v[0] := 1.25; a.v[1] := 2.5; a.v[2] := 3.75; a.k := 4;
  PrintInt(ar(a)); PrintLn("");
  var p: P; p.a := 3; p.b := 45;
  PrintInt(pk(p, 6)); PrintLn("");
  var d: DI; d.d := 1.75; d.i := 3;
  var b: B; b.a := 1; b.b := 2; b.c := 3;
  PrintInt(st(1, 1, 1, 1, 1, 1, d, 2.25, 0.5, b, 4)); PrintLn("");
  var i: int64 := 0;
  while (i < 3) {
    var r: B := mkb(1, 2, 3, 4, 5, i);
    PrintInt(r.a + 100 * r.b + 10000 * r.c); PrintLn("");
    i := i + 1;
  }
  PrintInt(sumb(mkb(1, 2, 3, 4, 5, 6))); PrintLn("");
  var w: B := weiter();
  PrintInt(sumb(w)); PrintLn("");
  var m: T3 := mk3(5);
  PrintInt(t3(m, 0)); PrintLn("");
  PrintInt(t3(mk3(1), 0)); PrintLn("");
  var mf: F3 := mkf(1.25);
  PrintInt(f3(mf, 0)); PrintLn("");
  var mn: N := mkn(8);
  PrintInt(nn(mn)); PrintLn("");
  var md: DI := mkdi(1.25, 77);
  PrintInt(((md.d * 4.0) as int64) + 100 * md.i); PrintLn("");
  return 0;
}
EOL
# Erwartung aus den Werten oben (C-Formeln):
erwartet="$(printf '%s\n' 7321 7151005 9053 9321 4151005 60453 \
  $((21 + 700 + 3000 + 90000 + 200000 + 1000000 + 20000000 + 300000000 + 4000000000)) \
  $((3 + 700 + 50000)) $((3 + 700 + 60000)) $((3 + 700 + 70000)) 110703 110703 \
  765 321 130905 8321 7705)"

lauf() { # ziel
  local aus
  if [ "$1" = x86 ]; then
    sed "s/\"LIB\"/\".\/libc3551.so\"/" "$T/t.lyx" > "$T/x.lyx"
    gcc -shared -fPIC -O1 -w "$T/c.c" -o "$T/libc3551.so" || { nok "x86: C baut nicht"; return; }
    (cd "$T" && "$LYXC" --std-path="$ROOT" x.lyx -o x86) >"$T/x86.log" 2>&1 || { nok "x86 uebersetzt nicht: $(grep -m1 error "$T/x86.log")"; return; }
    aus="$(cd "$T" && timeout 60 ./x86 2>&1)"
  else
    sed "s/\"LIB\"/\"c3551.dll\"/" "$T/t.lyx" > "$T/w.lyx"
    "$CLANG" --target=x86_64-pc-windows-msvc -ffreestanding -fno-builtin -O1 -w -c "$T/c.c" -o "$T/c.obj" &&
      "$WINLD" /dll /noentry /nodefaultlib "/out:$T/c3551.dll" "$T/c.obj" >/dev/null || { nok "win64: C baut nicht"; return; }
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

# Laute Ablehnungen: was nicht C-Layout ist, wird nicht geraten.
ab() { # name deklaration meldung
  printf '%s\n@cap(system.ffi)\nextern fn g(s: S): int64 link "l.so";\nfn main(): int64 { var v: %s; return g(v); }\n' "$2" "${4:-S}" > "$T/$1.lyx"
  if (cd "$T" && "$LYXC" --std-path="$ROOT" "$1.lyx" -o "$1") >"$T/$1.log" 2>&1; then nok "$1: nicht abgewiesen"
  elif grep -q "$3" "$T/$1.log"; then ok "$1: abgewiesen"
  else nok "$1: $(grep -m1 error "$T/$1.log")"; fi
}
# Gegenseite: Aliase, die KEIN Struct benennen, bleiben auf jedem Ziel zulaessig.
cat > "$T/frei.lyx" <<'EOL'
type B = struct { a: int64; };
type H = int64;
type F = fn(int64): int64;
@cap(system.ffi)
extern fn gp(p: ^B): int64 link "l.so";
@cap(system.ffi)
extern fn dp(p: ^H, q: H): H link "l.so";
@cap(system.ffi)
extern fn ap(f: F): H link "l.so";
fn main(): int64 { return 0; }
EOL
for z in x86_64 arm64 riscv64; do
  if (cd "$T" && "$LYXC" --target=$z --std-path="$ROOT" frei.lyx -o frei) >"$T/frei.log" 2>&1; then ok "$z: Nicht-Struct-Aliase uebersetzen"
  else nok "$z: $(grep -m1 error "$T/frei.log")"; fi
done
ab alias 'type R = struct { a: int64; }; type S = R;' "Typalias" R
ab methode 'type S = struct { a: int64; fn m(): int64 { return 1; } };' "#3551"
ab layout 'struct S { a: int8; b: int8; };' "C-Layout"

echo
echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
