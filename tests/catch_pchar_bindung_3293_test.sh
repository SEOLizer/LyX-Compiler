#!/usr/bin/env bash
# tests/catch_pchar_bindung_3293_test.sh — #3293: die Fangvariable eines
# getypten catch traegt den Typ aus `catch (b: T)` auf ALLEN IR-Zielen.
#
# Der Fehler: `catch (b: pchar) { PrintLn(b); }` uebersetzte auf x86, auf
# arm64 und riscv brach PrintLn mit "kann den Typ des Arguments nicht
# bestimmen" ab. Die Bindung bekam im IR-Weg keinen Typ (nur Struct-Typen
# wurden eingetragen), und PrintLn fragt genau nach dem Typ.
#
# Geprueft wird die WIRKUNG: die Ausgabe der Bindung ist der geworfene Text
# bzw. die geworfene Zahl. Der Gegenfall mit `catch (n: int64)` zeigt, dass
# der Typ aus der Klausel kommt und nicht aus dem Wert. Der Verdeckungsfall
# prueft, dass die Bindung den Typ der Klausel traegt, nicht den einer
# gleichnamigen aeusseren Variable.
#
# x86 laeuft direkt, arm64 und riscv64 unter qemu. Ein fehlender Emulator
# ist SKIP, kein Gruen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
# #2048: Emulatornamen einmal ueber den Helfer.
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

# out NAME QUELLE ERWARTET -- auf jedem lauffaehigen Ziel dieselbe Ausgabe.
out() {
  printf '%s\n' "$2" > "$TMP/c.lyx"
  _lauf "$1" "" "" "$3" "$TMP/c.x86"
  if [ -n "$QEMU_ARM64" ]; then _lauf "$1" arm64 "$QEMU_ARM64 -L /usr/aarch64-linux-gnu" "$3" "$TMP/c.arm64"
  else echo "SKIP $1 [arm64]: kein qemu-aarch64"; fi
  if [ -n "$QEMU_RISCV64" ]; then _lauf "$1" riscv64 "$QEMU_RISCV64 -L /usr/riscv64-linux-gnu" "$3" "$TMP/c.riscv64"
  else echo "SKIP $1 [riscv64]: kein qemu-riscv64"; fi
}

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

# Der Repro aus dem Issue, woertlich.
out "Repro #3293: catch (b: pchar) mit PrintLn(b)" 'import std.io;
fn main(): int64 {
    try { throw "boom"c; }
    catch (b: pchar) { PrintLn(b); }
    PrintLn("weiter");
    return 0;
}' 'boom
weiter'

# Gegenfall: derselbe Weg mit int64 -- die Klausel bestimmt die Ausgabe,
# der Wert allein nicht (ein Text darf nicht als Zahl und eine Zahl nicht als
# Text herauskommen).
out "Gegenfall: catch (n: int64) mit PrintLn(n)" 'import std.io;
fn main(): int64 {
    try { throw 42; }
    catch (n: int64) { PrintLn(IntToStr(n)); PrintLn(n); }
    return 0;
}' '42
42'

# Verdeckung: eine gleichnamige aeussere Variable mit ANDEREM Typ (int64)
# darf den Typ der Bindung (pchar) nicht gewinnen lassen.
out "Verdeckung: aeussere int64-Variable b, Bindung pchar" 'import std.io;
fn main(): int64 {
    var b: int64 := 7;
    try { throw "innen"c; }
    catch (b: pchar) { PrintLn(b); }
    PrintLn(IntToStr(b));
    return 0;
}' 'innen
7'

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
