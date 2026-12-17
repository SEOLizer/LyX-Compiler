#!/usr/bin/env bash
# tests/globale_struct_import_3385_test.sh — #3385 (Punkt 2): eine globale
# Struct-Variable aus einer IMPORTIERTEN Unit bekommt keinen Speicher.
#
# Vor dem Fix (Ursache: _modVarLaufzeit und der Anfangswert in ir_lower sahen
# nur das eigene Modul; der Fall #2014 fehlte auf der Modulvariablen-Seite):
# `var g: Pt;` mit Pt aus Unit mylib -> g ist 0, `g.y := 4` schreibt an
# Adresse 8 -> SIGSEGV auf arm64 und riscv64. x86 war nie betroffen.
#
# Messung: Feldwerte, die das Programm LIEST (34 = 3*10 + 4), nicht nur der
# Exit-Code. Und die Gegenprobe am Std-Mutex (globale `var mx: Mutex`, Lock und
# Unlock laufen) -- derselbe Fall aus dem Bestand (#3385).
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
case "$LYXC" in /*) ;; *) LYXC="$PWD/$LYXC" ;; esac   # der Test wechselt das Verzeichnis
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/mylib.lyx" <<'LYX'
unit mylib;

pub type Pt = struct {
  x: int64;
  y: int64;
};
LYX
cat > "$TMP/main.lyx" <<'LYX'
import mylib;

var g: Pt;

fn main(): int64 {
  g.x := 3;
  g.y := 4;
  var r: int64 := g.x * 10 + g.y;
  PrintLn(r);
  return 0;
}
LYX
cat > "$TMP/sd.lyx" <<'LYX'
struct Q {
  a: int64;
  b: int64;
}

var gq: Q;

fn main(): int64 {
  gq.b := 6;
  var r: int64 := gq.b;
  PrintLn(r);
  return 0;
}
LYX
cat > "$TMP/mx.lyx" <<'LYX'
import std.thread;

var mx: Mutex;

fn main(): int64 {
  mx := MutexNew();
  MutexLock(mx);
  MutexUnlock(mx);
  PrintLn("MUTEX");
  return 0;
}
LYX

# Die Import-Suche beginnt im Arbeitsverzeichnis (mylib.lyx liegt dort).
cd "$TMP" || exit 1
for p in main mx sd; do
  for t in linux arm64 riscv64; do
    if ! "$LYXC" --std-path="$ROOT" --target=$t "$p.lyx" -o "$p.$t" >"$p.$t.clog" 2>&1; then
      nok "$p fuer $t uebersetzt nicht (siehe $TMP/$p.$t.clog)"
    fi
  done
done

# Lauf: Ausgabe gegen Erwartung, nicht nur rc.
run() { # $1 Emulator (leer = nativ), $2 Programm, $3 Erwartung, $4 Name
  local out rc
  out="$( (ulimit -v 2000000; $1 "$TMP/$2" 2>/dev/null) )"; rc=$?
  if [ "$rc" -eq 0 ] && [ "$out" = "$3" ]; then ok "$4"; else nok "$4 (rc=$rc ausgabe=$out)"; fi
}
run "" main.linux 34 "x86-64: globale Struct aus importierter Unit, Feld 34"
run "" mx.linux MUTEX "x86-64: globale Mutex-Variable"
run "" sd.linux 6 "x86-64: globale struct-Deklaration (NK_STRUCT_DECL)"
if [ -n "$QEMU_ARM64" ]; then
  run "$QEMU_ARM64" main.arm64 34 "arm64: globale Struct aus importierter Unit, Feld 34"
  run "$QEMU_ARM64" mx.arm64 MUTEX "arm64: globale Mutex-Variable (#3385)"
  run "$QEMU_ARM64" sd.arm64 6 "arm64: globale struct-Deklaration (NK_STRUCT_DECL)"
else
  echo "HINWEIS: qemu-aarch64 fehlt -- arm64 nicht gemessen"
fi
if [ -n "$QEMU_RISCV64" ]; then
  run "$QEMU_RISCV64" main.riscv64 34 "riscv64: globale Struct aus importierter Unit, Feld 34"
  run "$QEMU_RISCV64" mx.riscv64 MUTEX "riscv64: globale Mutex-Variable (#3385)"
  run "$QEMU_RISCV64" sd.riscv64 6 "riscv64: globale struct-Deklaration (NK_STRUCT_DECL)"
else
  echo "HINWEIS: qemu-riscv64 fehlt -- riscv64 nicht gemessen"
fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
