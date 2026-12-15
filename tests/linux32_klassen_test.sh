#!/usr/bin/env bash
# tests/linux32_klassen_test.sh — #2552 Abnahme: Klassenlayout auf ILP32 (linux-i386, linux-arm32).
#
# Der Strukturpfad (ir_lower _layoutKern) legt Zeigerfelder mit 4 Byte an, der
# Klassenkopf der Typ-Id bleibt 4 Byte. Gemessen wird am ROHEN Objektspeicher:
# der Offset des Feldes mit dem Wert 99 und des Namenszeigers. Die erwarteten
# Offsets stehen je Ziel im Test; ein falscher Wert ist ein FAIL, kein Hinweis.
# Arrays bleiben auf 8 Byte je Element (IR-Indexzugriff rechnet mit 8), das wird
# hier als gemessene Abweichung festgehalten und geprueft.
#
# Breiten (int8/int16/int32/u8/u16/u32) mit Vorzeichen werden gegen x86-64
# verglichen. --map-file und --static-analysis muessen auf 32 Bit durchlaufen.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"
SRC="$TMP/src"; mkdir -p "$SRC"
prog() { cat > "$SRC/$1.lyx"; }

trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

QEMU_ARM="$(command -v qemu-arm || true)"

prog layout <<'LYXEOF'
import src.std.io;

pub type Knoten = class {
  wert: int64;
  name: pchar;
  next: pchar;
  tag: int64;
}

fn main(): int64 {
  var k: Knoten := new Knoten();
  k.wert := 7;
  k.name := "abc"c;
  k.next := 0 as pchar;
  k.tag := 99;
  var a: int64 := k as int64;
  var nm: int64 := k.name as int64;
  var nmLo: int64 := nm & 4294967295;
  var off: int64 := 0;
  var offTag: int64 := -1;
  var offName: int64 := -1;
  while off < 40 {
    var w: int64 := peek32(a + off);
    if w == 99 { offTag := off; }
    if w == nmLo { offName := off; }
    off := off + 4;
  }
  PrintLn(offName);
  PrintLn(offTag);
  return 0;
}
LYXEOF

prog widths <<'LYXEOF'
import src.std.io;

pub type Feld = class {
  a: int8;
  b: int16;
  c: int32;
  d: u8;
  e: u16;
  f: u32;
  g: int64;
}

fn main(): int64 {
  var o: Feld := new Feld();
  o.a := -5;
  o.b := -300;
  o.c := -70000;
  o.d := 200;
  o.e := 60000;
  o.f := 4000000000;
  o.g := -1234567890123;
  PrintLn(o.a);
  PrintLn(o.b);
  PrintLn(o.c);
  PrintLn(o.d);
  PrintLn(o.e);
  PrintLn(o.f);
  PrintLn(o.g);
  return 0;
}
LYXEOF

prog arrays <<'LYXEOF'
import src.std.io;

pub type Huelle = class {
  p: [3]pchar;
  q: [3]int64;
  tag: int64;
}

fn main(): int64 {
  var h: Huelle := new Huelle();
  var s1: pchar := "xyz"c;
  h.p[0] := "abc"c;
  h.p[1] := s1;
  h.p[2] := "uvw"c;
  h.q[0] := 11;
  h.q[1] := 22;
  h.q[2] := 33;
  h.tag := 99;
  var eq: bool := h.p[1] == s1;
  var q1: int64 := h.q[1];
  var q2: int64 := h.q[2];
  var tg: int64 := h.tag;
  var a: int64 := h as int64;
  var off: int64 := 0;
  var offTag: int64 := -1;
  while off < 64 {
    if peek32(a + off) == 99 { offTag := off; }
    off := off + 4;
  }
  PrintLn(eq);
  PrintLn(q1);
  PrintLn(q2);
  PrintLn(tg);
  PrintLn(offTag);
  return 0;
}
LYXEOF

# Erwartete Ausgaben je Ziel. Layout: Namenszeiger bei 8, Typ-Id-Kopf nicht
# belegt (keine virtuellen Methoden); Tag bei 24 auf LP64, bei 16 auf ILP32.
laufe() {  # laufe NAME ZIEL-FLAG QEMU-PRAEFIX  -> Ausgabe nach $TMP/NAME.ZIEL.out
  local p="$1" tag="$2" tgt="$3" run="$4"
  if ! ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" ${tgt:+--target=$tgt} "$SRC/$p.lyx" -o "$TMP/$p.$tag" ) >"$TMP/$p.$tag.log" 2>&1; then
    nok "$p/$tag: Uebersetzung schlug fehl: $(grep -m1 '^error\|^lyxc:' "$TMP/$p.$tag.log")"; return 1
  fi
  if [ -n "$run" ]; then
    ( timeout 60 $run "$TMP/$p.$tag" >"$TMP/$p.$tag.out" 2>/dev/null ); echo $? > "$TMP/$p.$tag.rc"
  else
    ( ulimit -v 2000000; timeout 60 "$TMP/$p.$tag" >"$TMP/$p.$tag.out" 2>/dev/null ); echo $? > "$TMP/$p.$tag.rc"
  fi
  return 0
}

pruef() {  # pruef NAME ZIEL ERWARTET-AUSGABE(mit \n)
  local p="$1" tag="$2" soll="$3"
  if [ "$(cat "$TMP/$p.$tag.rc")" != "0" ]; then nok "$p/$tag: Exit-Code $(cat "$TMP/$p.$tag.rc"), erwartet 0"; return; fi
  if [ "$(cat "$TMP/$p.$tag.out")" = "$soll" ]; then ok "$p/$tag: $(echo "$soll" | tr '\n' ' ')"
  else nok "$p/$tag: Ausgabe $(tr '\n' ' ' < "$TMP/$p.$tag.out") erwartet $(echo "$soll" | tr '\n' ' ')"; fi
}

# --- Layout: Offsets im rohen Objekt --------------------------------------
laufe layout x64 "" "" && pruef layout x64 "$(printf '8\n24')"
laufe layout i386 linux-i386 "" && pruef layout i386 "$(printf '8\n16')"
laufe layout arm32 linux-arm32 "$QEMU_ARM" && pruef layout arm32 "$(printf '8\n16')"

# --- Breiten mit Vorzeichen: identisch zu x86-64 ---------------------------
WID="$(printf '%s\n' -5 -300 -70000 200 60000 4000000000 -1234567890123)"
laufe widths x64 "" "" && pruef widths x64 "$WID"
laufe widths i386 linux-i386 "" && pruef widths i386 "$WID"
laufe widths arm32 linux-arm32 "$QEMU_ARM" && pruef widths arm32 "$WID"

# --- Arrays: Elemente 8 Byte, Rundreise gleich, Tag bei 48 -----------------
ARR="$(printf '%s\n' true 22 33 99 48)"
laufe arrays x64 "" "" && pruef arrays x64 "$ARR"
laufe arrays i386 linux-i386 "" && pruef arrays i386 "$ARR"
laufe arrays arm32 linux-arm32 "$QEMU_ARM" && pruef arrays arm32 "$ARR"

# --- Analysepfade auf 32 Bit --------------------------------------------------
# --static-analysis muss durchlaufen (vorher: Opcode 109 abgewiesen). --map-file
# hat auf ILP32 noch keinen Marken-Puffer: der Schalter wird LAUT abgewiesen,
# statt die Karte still wegzulassen. Dieser Test prueft genau diesen Stand.
# Sobald die Karte fuer 32 Bit geschrieben wird, wird der zweite Teil umgestellt.
for tg in linux-i386 linux-arm32; do
  if ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" --target="$tg" --static-analysis "$SRC/layout.lyx" -o "$TMP/sa.$tg" ) >"$TMP/sa.$tg.log" 2>&1; then
    ok "$tg: --static-analysis durchlaufen"
  else nok "$tg: --static-analysis: $(grep -m1 '^error' "$TMP/sa.$tg.log")"; fi
  if ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" --target="$tg" --map-file "$SRC/layout.lyx" -o "$TMP/map.$tg" ) >"$TMP/map.$tg.log" 2>&1; then
    nok "$tg: --map-file wurde ohne Karte akzeptiert"
  elif grep -q 'noch nicht umgesetzt (Marken-Puffer fehlt, #2552)' "$TMP/map.$tg.log"; then
    ok "$tg: --map-file laut abgewiesen (#2552, keine stille Auslassung)"
  else nok "$tg: --map-file: unerwartete Meldung: $(grep -m1 '^error' "$TMP/map.$tg.log")"; fi
done

echo "---"
echo "$PASS PASS / $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
