#!/usr/bin/env bash
# tests/var_ohne_startwert_3269_test.sh — #3269: eine lokale Variable ohne
# Startwert ist 0 (null bei Zeigern und Klassen), auf allen Zielen.
#
# Der Fehler: `var z: int64;` las auf arm64 den Rest eines frueheren Aufrufs
# (4 aus `dirty()`), x86 las 0. Der Repro ist der aus dem Issue, woertlich.
#
# Geprueft wird die WIRKUNG am Ergebnis. Der Gegenfall mit Startwert und die
# Zuweisung nach der Deklaration zeigen, dass nur der fehlende Startwert
# nullt -- ein Test, der nur 0 sieht, waere auch von einem Zeitpunkt vor der
# Deklaration erfuellt.
#
# x86 laeuft direkt, arm64 und riscv64 unter qemu; lyxos, wasm32 und esp32
# werden uebersetzt (Gleicher IR-Weg wie arm64, gemeinsame Lowerung).
# Ein fehlender Emulator ist SKIP, kein Gruen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
# #2048: Emulatornamen einmal ueber den Helfer.
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

_lauf() { # name, ziel ("" = Host), emulator, erwartet, binaer
  local nm="$1" z="$2" emu="$3" want="$4" bin="$5" got rc
  local tf=(); [ -n "$z" ] && tf=(--target="$z")
  if ! ( cd "$TMP" && ulimit -v 4000000; timeout 300 "$LYXC" --std-path="$ROOT" "${tf[@]}" c.lyx -o "$bin" ) > "$TMP/c.$z.log" 2>&1; then
    echo "FAIL $nm [${z:-x86}]: uebersetzt nicht: $(tail -1 "$TMP/c.$z.log")"; FAIL=$((FAIL+1)); return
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

# out NAME QUELLE ERWARTET [ZIELE] -- auf jedem lauffaehigen Ziel dieselbe
# Ausgabe; ZIELE nennt die Uebersetzungsziele ohne Lauf (Vorgabe: lyxos, wasm32).
# esp32 fehlt bewusst: ohne Puffer gibt es dort keine Ausgabe (IntToStr, #1848).
out() {
  printf '%s\n' "$2" > "$TMP/c.lyx"
  _lauf "$1" "" "" "$3" "$TMP/c.x86"
  if [ -n "$QEMU_ARM64" ]; then _lauf "$1" arm64 "$QEMU_ARM64 -L /usr/aarch64-linux-gnu" "$3" "$TMP/c.arm64"
  else echo "SKIP $1 [arm64]: kein qemu-aarch64"; fi
  if [ -n "$QEMU_RISCV64" ]; then _lauf "$1" riscv64 "$QEMU_RISCV64 -L /usr/riscv64-linux-gnu" "$3" "$TMP/c.riscv64"
  else echo "SKIP $1 [riscv64]: kein qemu-riscv64"; fi
  for z in ${4:-lyxos wasm32}; do
    if ! ( cd "$TMP" && timeout 300 "$LYXC" --std-path="$ROOT" --target="$z" c.lyx -o "$TMP/c.$z" ) > "$TMP/c.$z.log" 2>&1; then
      echo "FAIL $1 [$z]: uebersetzt nicht: $(tail -1 "$TMP/c.$z.log")"; FAIL=$((FAIL+1))
    fi
  done
}

# Der Repro aus dem Issue, woertlich. f(-1) ruft `return z` mit z ohne
# Startwert; dirty() hat vorher 4 und 9 in dieselben Plaetze geschrieben.
out "Repro #3269: var z ohne Startwert liest 0" 'import std.io;
fn dirty(): int64 { var d: int64 := 4; var e: int64 := 9; return d + e; }
fn f(i: int64): int64 { var z: int64; if (i < 0) { return z; } return 7; }
fn main(): int64 {
  var d: int64 := dirty();
  PrintLn(IntToStr(f(-1)));
  PrintLn(IntToStr(f(1)));
  return 0;
}' '0
7'

# Die anderen Skalartypen: ebenfalls 0. Gleitkomma getrennt, weil esp32 die
# f64-Konstante 1.0 nicht uebersetzt (#2149, eigener Befund): der Fall geht
# nur auf die Ziele, die f64 tragen.
out "Skalare ohne Startwert: bool, int8" 'import std.io;
fn dirty(): int64 { var d: int64 := 99; var e: int64 := 99; return d + e; }
fn g(): int64 {
  var b: bool;
  var i: int8;
  if (b) { PrintLn("bool"); } else { PrintLn("bool0"); }
  PrintLn(IntToStr(i));
  return 0;
}
fn main(): int64 {
  var d: int64 := dirty();
  g();
  return 0;
}' 'bool0
0'

out "f64 ohne Startwert ist 0.0" 'import std.io;
fn dirty(): int64 { var d: int64 := 99; var e: int64 := 99; return d + e; }
fn g(): int64 {
  var x: f64;
  if (x == 0.0) { PrintLn("f64 null"); } else { PrintLn("f64 ungleich"); }
  return 0;
}
fn main(): int64 {
  var d: int64 := dirty();
  g();
  return 0;
}' 'f64 null' 'lyxos wasm32'

# Gegenprobe: ein Startwert gilt unveraendert, und eine Zuweisung nach der
# Deklaration ueberschreibt die 0.
# Im Schleifenkoerper wird die Deklaration je Durchlauf ausgefuehrt: jeder
# Durchlauf beginnt mit 0, auch nachdem der vorige 5 zugewiesen hat. Gemessen
# auf x86 und arm64 gleich (0 0); das ist die Aussage, die docs/ebnf.md trifft.
out "Schleifenkoerper: jeder Durchlauf beginnt mit 0" 'import std.io;
fn main(): int64 {
  var i: int64 := 0;
  while (i < 2) { var z: int64; PrintLn(IntToStr(z)); z := 5; i := i + 1; }
  return 0;
}' '0
0'

out "Gegenprobe: Startwert und spaetere Zuweisung" 'import std.io;
fn main(): int64 {
  var a: int64 := 5;
  var w: int64;
  w := 3;
  PrintLn(IntToStr(a));
  PrintLn(IntToStr(w));
  return 0;
}' '5
3'

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
