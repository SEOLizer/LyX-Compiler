#!/usr/bin/env bash
# tests/kleinreste_g123g_test.sh -- Kleinreste Tanz 1+2+3, Strang G
# (#3233 #3234; weitere Abschnitte siehe unten).
#
# Gemessen wird die WIRKUNG am Erzeugnis (Ausgabe des laufenden Programms),
# nicht die Uebersetzbarkeit. Je Fall beide Seiten: das Gekuerzte/Bool-Gedruckte
# stimmt UND der unbeteiligte Nachbar (int64-Element, int64-Aufruf) bleibt wie er ist.
#
#   #3233  Print eines bool-Aufrufs ueber Funktionszeiger druckt true/false, nicht 1/0
#   #3234  [N]u8/u16/i8/i32-Elemente werden beim Speichern gekuerzt (x86, arm64, riscv64)

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
. "$ROOT/tests/lib/lyxc_guard.sh"
. "$ROOT/tests/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ulimit -c 0 2>/dev/null
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
bad() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

quelle() { cat > "$TMP/$1.lyx"; }
uebers() {
  ( cd "$ROOT" && "$LYXC" --std-path="$ROOT" --target="${2:-linux}" "$TMP/$1.lyx" -o "$TMP/$1.bin" ) >"$TMP/$1.log" 2>&1
  RC=$?
}
# fall <name> <ziel: linux|arm64|riscv> <erwartete Ausgabe> <Beschreibung>
fall() {
  local n="$1" t="$2" erw="$3" was="$4" ausf=""
  case "$t" in
    arm64)  [ -n "$QEMU_ARM64" ]   || { bad "$was (qemu-arm64 fehlt -- NICHT gemessen)"; return; }; ausf="$QEMU_ARM64";;
    riscv)  [ -n "$QEMU_RISCV64" ] || { bad "$was (qemu-riscv64 fehlt -- NICHT gemessen)"; return; }; ausf="$QEMU_RISCV64";;
  esac
  uebers "$n" "$t"
  if [ "$RC" != "0" ]; then bad "$was (uebersetzt nicht: $(grep -m1 -iE 'error|kann' "$TMP/$n.log" | cut -c1-120))"; return; fi
  local got; got=$( ( ulimit -v 4000000; $ausf "$TMP/$n.bin" ) 2>&1 | grep -v '^$' )
  if [ "$got" = "$erw" ]; then ok "$was"; else bad "$was (erwartet '$(echo "$erw" | tr '\n' '|')', bekommen '$(echo "$got" | head -8 | tr '\n' '|')')"; fi
}

# --- #3233 --------------------------------------------------------------------
quelle fp_bool <<'E'
fn rb(): bool { return true; }
fn rf(): bool { return false; }
fn ri(): int64 { return 1; }
type Cb = fn(): bool;
var g: fn(): bool;
fn ueberParam(h: fn(): bool): void { PrintLn(h()); }
fn main(): int64 {
  var f: fn(): bool := rb;
  PrintLn(f());
  var n: fn(): bool := rf;
  PrintLn(n());
  var t: [2]fn(): bool;
  t[0] := rb;
  t[1] := rf;
  PrintLn(t[0]());
  PrintLn(t[1]());
  g := rb;
  PrintLn(g());
  ueberParam(rf);
  var c: Cb := rb;
  PrintLn(c());
  var l := fn(): bool { return true; };
  PrintLn(l());
  var gi: fn(): int64 := ri;
  PrintLn(gi());
  return 0;
}
E
fall fp_bool linux "true
false
true
false
true
false
true
true
1" "#3233 x86: bool-Aufruf ueber Zeiger (Local, Feld, Global, Parameter, Alias, Lambda) druckt true/false, int64-Zeiger weiter 1"

# --- #3234 --------------------------------------------------------------------
quelle schmal <<'E'
var ga: [2]u8;
fn main(): int64 {
  var b: [2]u8;
  b[0] := 300;
  PrintLn(b[0] as int64);
  var c: [2]u16;
  c[1] := 70000;
  PrintLn(c[1] as int64);
  var d: [2]int32;
  d[0] := 5000000000;
  PrintLn(d[0] as int64);
  var s: [3]i8;
  s[0] := 200;
  var k: int64 := 1;
  s[k] := 129;
  PrintLn(s[0] as int64);
  PrintLn(s[1] as int64);
  var e: u8[] := new u8[3];
  e[0] := 300;
  PrintLn(e[0] as int64);
  ga[1] := 300;
  PrintLn(ga[1] as int64);
  var w: [2]int64;
  w[0] := 5000000000;
  PrintLn(w[0]);
  var m: [2]u8;
  m[0] := 255;
  PrintLn(m[0] as int64);
  return 0;
}
E
ERW="44
4464
705032704
-56
-127
44
44
5000000000
255"
for t in linux arm64 riscv; do
  fall schmal "$t" "$ERW" "#3234 $t: schmale Array-Elemente werden beim Speichern gekuerzt, int64-Element und Grenzwert 255 bleiben"
done

echo
echo "$PASS PASS, $FAIL FAIL"
[ "$FAIL" = "0" ]
