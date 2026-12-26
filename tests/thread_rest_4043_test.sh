#!/usr/bin/env bash
# #4043 -- Reste aus #4009/#4010:
#   * arm64/riscv64: ein `extern fn free` des Programms fing auch die free-Rufe
#     importierter Units ab ("free(): invalid size").
#   * src/std/alloc.lyx ohne Schloss: zwei Threads bekamen denselben Block.
#   * Windows: Fremdthreads (CreateThread) neben dem ungesperrten std.alloc-Pool.
#   * macOS: dasselbe (pthread_create aus libSystem).
#   * std.rt-Pool "startet unter qemu-arm64 nicht": am 2026-12-25 nicht
#     reproduzierbar (statisch und dynamisch, je 30-60 Laeufe); hier gehalten.
#   * Dasselbe mit dem `extern fn free` in einer IMPORTIERTEN Unit: je nach
#     Importreihenfolge (x86) bzw. immer (arm64/riscv64) rc 139.
set -u
cd "$(dirname "$0")/.."
LYXC="${LYXC:-./lyxc}"; LYXC=$(realpath "$LYXC")   # absolut: unten wird das Verzeichnis gewechselt
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"   # #1294
. tests/lib/qemu.sh

PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)" || exit 1
trap 'rm -rf "$TMP"' EXIT
ulimit -c 0

mkdir -p "$TMP/q"
cat > "$TMP/q/u.lyx" <<'LYX'
unit q.u;
import std.alloc;
pub fn G(): int64 { var p: int64 := alloc(64); poke64(p, 1); free(p, 64); return 1; }
LYX
cat > "$TMP/frei.lyx" <<'LYX'
import q.u;
import std.scope;
import std.rt;
@cap(system.unsafe.format_string)
extern fn free(p: int64): void link "libc.so.6";
var s: int64 := 0;
fn w(a: int64): int64 { var u: int64 := atomic_fetch_add(@s, G()); return 0; }
fn main(): int64 {
  var e: int64 := 0;
  var i: int64 := 0;
  while (i < 20) { scope e { spawn fn(): int64 { var u: int64 := atomic_fetch_add(@s, G()); return 0; }; } i := i + 1; }
  var n: int64 := RtStartMit(1);
  i := 0;
  while (i < 100) { var h: int64 := RtSpawn(w as int64, i); RtJoin(h); RtAufgabeFreigeben(h); i := i + 1; }
  PrintStr("s="); PrintInt(s); PrintLn("");
  return 0;
}
LYX
cat > "$TMP/arena.lyx" <<'LYX'
import src.std.alloc;
@cap(system.unsafe.format_string)
extern fn pthread_create(t: int64, attr: int64, start: fn(int64): int64, arg: int64): int32 link "libc.so.6";
@cap(system.unsafe.format_string)
extern fn pthread_join(t: int64, ret: int64): int32 link "libc.so.6";
var bad: int64 := 0;
fn w(id: int64): int64 {
  var i: int64 := 0;
  while (i < 100000) {
    var p: int64 := alloc(64);
    poke64(p, id);
    var k: int64 := 0; while (k < 20) { k := k + 1; }
    if (peek64(p) != id) { var u: int64 := atomic_fetch_add(@bad, 1); }
    i := i + 1;
  }
  return 0;
}
fn main(): int64 {
  var t: int64 := alloc(64);
  var i: int64 := 0;
  while (i < 8) { if (pthread_create(t + i*8, 0, w, i + 1) as int64 != 0) { return 2; } i := i + 1; }
  i := 0;
  while (i < 8) { var r: int32 := pthread_join(peek64(t + i*8), 0); i := i + 1; }
  PrintStr("corrupted="); PrintInt(bad); PrintLn("");
  return 0;
}
LYX

# statisch (ohne extern), also clone-Weg: Start mit 1, 4 und allen Kernen
cat > "$TMP/pool.lyx" <<'LYX'
import std.rt;
var s: int64 := 0;
fn w(a: int64): int64 { var u: int64 := atomic_fetch_add(@s, a); return 0; }
fn lauf(): void {
  var i: int64 := 1;
  while (i <= 100) { var h: int64 := RtSpawn(w as int64, i); RtJoin(h); RtAufgabeFreigeben(h); i := i + 1; }
  PrintStr("s="); PrintInt(s); PrintLn("");
}
fn main(): int64 {
  var n: int64 := RtStartMit(@N@);
  if (n < 1) { PrintLn("kein Start"); return 1; }
  lauf();
  return 0;
}
LYX
sed 's/@N@/1/' "$TMP/pool.lyx" > "$TMP/pool1.lyx"
sed 's/@N@/4/' "$TMP/pool.lyx" > "$TMP/pool4.lyx"
sed 's/RtStartMit(@N@)/RtStart()/' "$TMP/pool.lyx" > "$TMP/pool0.lyx"

# `extern fn free` in einer importierten Unit: der Ruf free(p, 64) in o.u gehoert
# std.alloc, der Ruf free(p) in o.v der libc. libc-free auf einen std.alloc-Block
# braeche ab; dass o.v wirklich die libc ruft, zeigt die Wiederverwendung (9 statt
# 2). Fuer o.u ist sie neben dem Scope-Thread nicht deterministisch -- der
# Objekttest misst sie einfaedig.
mkdir -p "$TMP/o"
cat > "$TMP/o/u.lyx" <<'LYX'
unit o.u;
import std.alloc;
pub fn G(): int64 { var p: int64 := alloc(64); poke64(p, 1); free(p, 64); return 1; }
LYX
cat > "$TMP/o/v.lyx" <<'LYX'
unit o.v;
@cap(system.unsafe.format_string)
extern fn free(p: int64): void link "libc.so.6";
@cap(system.unsafe.format_string)
extern fn malloc(n: int64): int64 link "libc.so.6";
pub fn H(): int64 { var p: int64 := malloc(32); free(p); var r: int64 := malloc(32); if (r != p) { return 9; } free(r); return 2; }
LYX
for n in "ord_u u v" "ord_v v u"; do
  read -r name a b <<< "$n"
  cat > "$TMP/$name.lyx" <<LYX
import o.$a;
import o.$b;
import std.scope;
var s: int64 := 0;
fn main(): int64 {
  var e: int64 := 0; var i: int64 := 0;
  while (i < 50) { var x: int64 := G() + H(); s := s + x; scope e { spawn fn(): int64 { var y: int64 := atomic_fetch_add(@s, G()); return 0; }; } i := i + 1; }
  PrintInt(s); PrintLn(""); return 0;
}
LYX
done
# Gegenseite: eine extern-Deklaration gilt weiter fuer alle, die sie importieren --
# direkt (o.a, o.b auf o.x), mittelbar (main, o.c) und per `w.*` neben std.alloc.
printf 'unit o.x;\n@cap(system.unsafe.format_string)\nextern fn labs(x: int64): int64 link "libc.so.6";\n' > "$TMP/o/x.lyx"
for u in a b; do printf 'unit o.%s;\nimport o.x;\npub fn F%s(): int64 { return labs(0-7); }\n' $u $u > "$TMP/o/$u.lyx"; done
printf 'unit o.c;\nimport o.a;\npub fn Fc(): int64 { return labs(0-7) + Fa(); }\n' > "$TMP/o/c.lyx"
mkdir -p "$TMP/w"
printf 'unit w.f;\n@cap(system.unsafe.format_string)\nextern fn free(p: int64): void link "libc.so.6";\n@cap(system.unsafe.format_string)\nextern fn malloc(n: int64): int64 link "libc.so.6";\n' > "$TMP/w/f.lyx"
printf 'unit o.d;\nimport std.alloc;\nimport w.*;\npub fn Fd(): int64 { var p: int64 := malloc(32); free(p); var r: int64 := malloc(32); if (r != p) { return 9; } free(r); return 2; }\n' > "$TMP/o/d.lyx"
printf 'import o.d;\nfn main(): int64 { PrintInt(Fd()); PrintLn(""); return 0; }\n' > "$TMP/stern.lyx"
printf 'import o.c;\nimport o.b;\nfn main(): int64 { PrintInt(labs(0-7) + Fb() + Fc()); PrintLn(""); return 0; }\n' > "$TMP/raute.lyx"

# lauf <name> <erwartete Ausgabe>
lauf() {
  local n="$1" soll="$2" ziel q z ist
  for ziel in x86_64 arm64 riscv64; do
    q=""; z=""
    case "$ziel" in
      arm64)   [ -n "$QEMU_ARM64" ] && [ -d /usr/aarch64-linux-gnu ] || { echo "SKIP $n $ziel"; continue; }
               q="$QEMU_ARM64 -L /usr/aarch64-linux-gnu"; z="--target=arm64" ;;
      riscv64) [ -n "$QEMU_RISCV64" ] && [ -d /usr/riscv64-linux-gnu ] || { echo "SKIP $n $ziel"; continue; }
               q="$QEMU_RISCV64 -L /usr/riscv64-linux-gnu"; z="--target=riscv64" ;;
    esac
    if ! "$LYXC" --std-path=. -I"$TMP" $z "$TMP/$n.lyx" -o "$TMP/$n.$ziel" > "$TMP/$n.log" 2>&1; then
      nok "$n $ziel uebersetzt nicht: $(grep -i error "$TMP/$n.log" | head -1)"; continue
    fi
    ist=$(timeout 120 $q "$TMP/$n.$ziel" 2>&1 | tr '\n' '|')
    [ "$ist" = "$soll" ] && ok "$n $ziel: $soll" || nok "$n $ziel: '$ist' statt '$soll'"
  done
}
lauf frei 's=120|'
lauf ord_u '200|'
lauf ord_v '200|'
lauf raute '28|'
# nur x86-64: der IR-Weg liest `import w.*;` gar nicht (eigener Defekt)
if "$LYXC" --std-path=. -I"$TMP" "$TMP/stern.lyx" -o "$TMP/stern" > "$TMP/stern.log" 2>&1; then
  ist=$(timeout 60 "$TMP/stern" 2>&1 | tr '\n' '|')
  [ "$ist" = '2|' ] && ok "stern x86_64: 2|" || nok "stern: '$ist' statt '2|'"
else nok "stern uebersetzt nicht: $(grep -i error "$TMP/stern.log" | head -1)"; fi
lauf arena 'corrupted=0|'
lauf pool1 's=5050|'
lauf pool4 's=5050|'
lauf pool0 's=5050|'

# macOS hat hier kein Geraet: am Erzeugnis pruefen, dass _apoolThreads mit
# Bindung 1 ist und ohne 0. Eine eigene std.alloc rahmt die Zelle mit Marken.
mkdir -p "$TMP/m/std"
cat > "$TMP/m/std/alloc.lyx" <<'LYX'
unit std.alloc;
pub var _mA: int64 := 0x1122334455667788;
pub var _apoolThreads: int64 := 0;
pub var _mB: int64 := 0x7766554433221199;
pub fn Zelle(): int64 { return _mA + _apoolThreads + _mB; }
LYX
printf 'import std.alloc;\n@cap(system.unsafe.format_string)\nextern fn pthread_self(): int64 link "libSystem.B.dylib";\nfn main(): int64 { var p: int64 := pthread_self(); return Zelle(); }\n' > "$TMP/m/mit.lyx"
printf 'import std.alloc;\nfn main(): int64 { return Zelle(); }\n' > "$TMP/m/ohne.lyx"
LYXC_ABS="$(realpath "$LYXC")"
for f in mit:1 ohne:0; do
  n="${f%:*}"
  # aus $TMP/m heraus: das Arbeitsverzeichnis schlaegt --std-path
  if (cd "$TMP/m" && "$LYXC_ABS" --std-path="$TMP/m" --target=macos-x86_64 "$n.lyx" -o "$n" > "$n.log" 2>&1); then
    ist=$(od -An -v -tx1 "$TMP/m/$n" | tr -d ' \n' | grep -o '8877665544332211[0-9a-f]\{16\}9911223344556677' | head -1 | cut -c17-32)
    [ "$ist" = "0${f#*:}00000000000000" ] && ok "macos $n Bindung: _apoolThreads=${f#*:}" || nok "macos $n: Zelle '$ist'"
  else nok "macos $n uebersetzt nicht: $(grep -im1 error "$TMP/m/$n.log")"; fi
done

if command -v wine >/dev/null 2>&1; then
  cat > "$TMP/win.lyx" <<'LYX'
import std.alloc;
@cap(system.unsafe.format_string)
extern fn CreateThread(a: int64, s: int64, f: fn(int64): int64, p: int64, fl: int64, id: int64): int64 link "kernel32.dll";
@cap(system.unsafe.format_string)
extern fn WaitForSingleObject(h: int64, ms: int64): int64 link "kernel32.dll";
var bad: int64 := 0;
fn w(id: int64): int64 {
  var i: int64 := 0;
  while (i < 100000) {
    var p: int64 := alloc(64);
    poke64(p, id);
    var k: int64 := 0; while (k < 20) { k := k + 1; }
    if (peek64(p) != id) { var u: int64 := atomic_fetch_add(@bad, 1); }
    free(p, 64);
    i := i + 1;
  }
  return 0;
}
fn main(): int64 {
  var t: int64 := alloc(64);
  var i: int64 := 0;
  while (i < 8) { poke64(t + i*8, CreateThread(0, 0, w, i + 1, 0, 0)); i := i + 1; }
  i := 0;
  while (i < 8) { var r: int64 := WaitForSingleObject(peek64(t + i*8), 4294967295); i := i + 1; }
  PrintStr("corrupted="); PrintInt(bad); PrintLn("");
  return 0;
}
LYX
  if "$LYXC" --std-path=. --target=win64 "$TMP/win.lyx" -o "$TMP/win.exe" > "$TMP/win.log" 2>&1; then
    ist=$(cd "$TMP" && WINEDEBUG=-all timeout 180 wine win.exe 2>/dev/null | tr -d '\r\n')
    [ "$ist" = corrupted=0 ] && ok "win64: CreateThread + alloc" || nok "win64: '$ist' statt corrupted=0"
  else nok "win64 uebersetzt nicht: $(grep -i error "$TMP/win.log" | head -1)"; fi
else echo "SKIP win64 (wine fehlt)"; fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
