#!/usr/bin/env bash
# tests/ffi_callback_3793_test.sh — #3793: C ruft eine IMPORTIERTE Lyx-Funktion
# (Gleitkomma, Struct nach Wert) ueber die C-ABI-Huelle (x86-64, arm64,
# riscv64, win64). Eine Funktions-VARIABLE mit solcher Signatur wird laut
# abgewiesen (vorher still falscher Wert); eine reine Ganzzahl-Variable bleibt.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. "$ROOT/tests/lib/qemu.sh"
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
typedef struct { double d; long long i; } DI;
API long long r_f(double (*g)(double)) { return (long long)(g(2.5) * 10); }
API long long r_s(long long (*g)(DI)) { DI s = { 1.5, 4 }; return g(s); }
API long long r_i(long long (*g)(long long)) { return g(20); }
EOC
cat > "$T/u3793.lyx" <<'EOL'
unit u3793;
pub type DI = struct { d: f64; i: int64; };
pub fn zwei(x: f64): f64 { return x * 2.0; }
pub fn ks(s: DI): int64 { return ((s.d * 4.0) as int64) + 100 * s.i; }
EOL
cat > "$T/t.lyx" <<'EOL'
import std.io;
import u3793;
fn inc(x: int64): int64 { return x + 1; }
@cap(system.ffi)
extern fn r_f(g: fn(f64): f64): int64 link "LIB";
@cap(system.ffi)
extern fn r_s(g: fn(DI): int64): int64 link "LIB";
@cap(system.ffi)
extern fn r_i(g: fn(int64): int64): int64 link "LIB";
fn main(): int64 {
  var h: fn(int64): int64 := inc;
  PrintInt(r_f(zwei)); PrintLn("");
  PrintInt(r_s(ks)); PrintLn("");
  PrintInt(r_i(h)); PrintLn("");
  return 0;
}
EOL
erwartet="$(printf '50\n406\n21')"

bau() { # ziel so-compiler libname flags...
  sed "s|\"LIB\"|\"$3\"|" "$T/t.lyx" > "$T/$1.lyx"
  (cd "$T" && "$LYXC" $4 --std-path="$ROOT" -I . $1.lyx -o $1.bin) >"$T/$1.log" 2>&1 || { nok "$1 uebersetzt nicht: $(grep -m1 error "$T/$1.log")"; return 1; }
}
pruefe() { if [ "$2" = "$erwartet" ]; then ok "$1: Werte wie erwartet"; else nok "$1: $(echo "$2" | tr '\n' ' ')"; fi; }

for z in x86 arm64 riscv64; do
  case $z in
    x86) CC=gcc; fl=""; lauf="" ;;
    arm64) CC=aarch64-linux-gnu-gcc; fl=--target=arm64; lauf="$QEMU_ARM64 -L /usr/aarch64-linux-gnu" ;;
    riscv64) CC=riscv64-linux-gnu-gcc; fl=--target=riscv64; lauf="$QEMU_RISCV64 -L /usr/riscv64-linux-gnu" ;;
  esac
  command -v $CC >/dev/null || { echo "SKIP $z: $CC fehlt"; continue; }
  [ $z = x86 ] || command -v ${lauf%% *} >/dev/null || { echo "SKIP $z: qemu fehlt"; continue; }
  mkdir -p "$T/l$z"
  $CC -shared -fPIC -O1 -w "$T/c.c" -o "$T/l$z/libc3793.so" || { nok "$z: C baut nicht"; continue; }
  bau $z $CC libc3793.so "$fl" || continue
  if [ $z = x86 ]; then aus="$(cd "$T" && LD_LIBRARY_PATH="$T/l$z" timeout 60 ./$z.bin 2>&1)"
  else aus="$(cd "$T" && timeout 60 $lauf -E LD_LIBRARY_PATH="$T/l$z" ./$z.bin 2>&1)"; fi
  pruefe $z "$aus"
done

CLANG="$(command -v clang || command -v clang-21 || command -v clang-20 || command -v clang-19 || command -v clang-18)"
WINLD="$(command -v lld-link || true)"
if [ -z "$WINLD" ] && command -v rustc >/dev/null; then WINLD="$(ls "$(rustc --print sysroot)"/lib/rustlib/*/bin/gcc-ld/lld-link 2>/dev/null | head -1)"; fi
WINE="$(command -v wine64 || command -v wine)"
if [ -n "$CLANG" ] && [ -n "$WINLD" ] && [ -n "$WINE" ]; then
  "$CLANG" --target=x86_64-pc-windows-msvc -ffreestanding -fno-builtin -O1 -w -c "$T/c.c" -o "$T/c.obj" &&
    "$WINLD" /dll /noentry /nodefaultlib "/out:$T/c3793.dll" "$T/c.obj" >/dev/null &&
    # ohne die Ganzzahl-Variable: unter win64 ist der Lyx-Eintrag nicht MS-ABI (#3793, Rest)
    { sed -i 's|PrintInt(r_i(h)); PrintLn("");||' "$T/t.lyx"; bau win64 x c3793.dll --target=win64; } &&
    erwartet="$(printf '50\n406')" pruefe win64 "$(cd "$T" && WINEDEBUG=-all WINEDLLOVERRIDES=winedbg.exe=d timeout 100 "$WINE" win64.bin 2>/dev/null | tr -d '\r')"
  sed 's|"LIB"|"c3793.dll"|' "$T/x86.lyx" > "$T/wv.lyx"
  if (cd "$T" && "$LYXC" --target=win64 --std-path="$ROOT" -I . wv.lyx -o wv.exe) >"$T/wv.log" 2>&1; then nok "win64: Ganzzahl-Variable angenommen (still Muell)"
  elif grep -q '#3793' "$T/wv.log"; then ok "win64: Ganzzahl-Variable laut abgewiesen"
  else nok "win64 Variable: $(grep -m1 error "$T/wv.log")"; fi
else echo "SKIP win64 NICHT GEMESSEN: clang, lld-link oder wine fehlt"; fi

cp "$T/x86.lyx" "$T/t.lyx"
# Funktions-Variable mit Gleitkomma: laut statt still falsch
sed 's|r_f(zwei)|r_f(f)|; s|var h:|var f: fn(f64): f64 := zwei;\n  var h:|' "$T/t.lyx" > "$T/v.lyx"
if (cd "$T" && "$LYXC" --std-path="$ROOT" -I . v.lyx -o v.bin) >"$T/v.log" 2>&1; then nok "f64-Variable angenommen"
elif grep -q '#3793' "$T/v.log"; then ok "f64-Variable laut abgewiesen"
else nok "f64-Variable: $(grep -m1 error "$T/v.log")"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
