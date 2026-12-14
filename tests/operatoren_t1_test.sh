#!/bin/bash
# T1 — die acht Operator-Lastenhefte einer Runde:
#
#   #2810  between ... and ...        (Bereichspruefung, Grenzen einschliesslich)
#   #2811  in {…}                     (Zugehoerigkeit; pchar und ConstExpr waren offen)
#   #2812  overlaps                   (zwei Bereiche beruehren sich)
#   #2817  +| -| *|                   (Saettigung statt Umschlag)
#   #2820  <<< >>>                    (Rotation auf 64 Bit)
#   #2821  ?[…]                       (Index oder null)
#   #2822  **                         (Potenz, rechtsassoziativ)
#   #2832  downto/step mit `in`       (Richtung und Schrittweite)
#
# Gemessen wird der WERT, nicht das Vorhandensein: jeder Fall rechnet und
# vergleicht die Ausgabe. Ein Test auf "Operator uebersetzt" waere fuer #2811
# gruen gewesen, obwohl `land in {"DE","AT"}` still falsch war und
# `con C: bool := (200 in {A, B})` immer false.
#
# Gefahren wird auf x86-64 UND auf arm64/riscv64 unter qemu: x86 hat einen
# eigenen AST-Codegen, alle anderen Ziele gehen durch ir_lower. Ein Operator,
# der nur auf einem der beiden Wege richtig rechnet, faellt in diesem Baum
# erfahrungsgemaess erst am Geraet auf (#1786, #1787, #1798, #2882).
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="tests/lib/lyxc_guard.sh"; [ -f "$_g" ] && . "$_g"
. tests/lib/qemu.sh
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2${3:+ — $3}"; fi; }

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# misst <name> <erwartete-ausgabe-einzeilig> ; Quelltext auf stdin
misst() {
  local name="$1"; local soll="$2"
  cat > "$T/p.lyx"
  if ! timeout 200 "$LYXC" "$T/p.lyx" -o "$T/p.x86" >"$T/log" 2>&1; then
    pr bad "$name (x86 uebersetzen)" "$(grep -iE 'error|fehler' "$T/log" | head -1)"
    return
  fi
  local ist
  ist=$(timeout 60 "$T/p.x86" 2>&1 | tr '\n' ' ' | sed 's/ *$//')
  if [ "$ist" = "$soll" ]; then pr ok "$name (x86)"; else pr bad "$name (x86)" "ist '$ist', soll '$soll'"; fi

  local ziel emu
  for ziel in arm64 riscv; do
    if [ "$ziel" = arm64 ]; then emu="$QEMU_ARM64"; else emu="$QEMU_RISCV64"; fi
    [ -n "$emu" ] || { echo "SKIP $name ($ziel): kein Emulator"; continue; }
    if ! timeout 200 "$LYXC" "$T/p.lyx" --target=$ziel -o "$T/p.$ziel" >"$T/log" 2>&1; then
      pr bad "$name ($ziel uebersetzen)" "$(grep -iE 'error|fehler' "$T/log" | head -1)"
      continue
    fi
    ist=$(timeout 120 "$emu" "$T/p.$ziel" 2>&1 | tr '\n' ' ' | sed 's/ *$//')
    if [ "$ist" = "$soll" ]; then pr ok "$name ($ziel)"; else pr bad "$name ($ziel)" "ist '$ist', soll '$soll'"; fi
  done
}

# ── #2810 between: beide Seiten, Grenzen einschliesslich, Negation
misst "#2810 between" "ja nein rand-unten rand-oben negiert" <<'LYX'
fn main(): int64 {
  var a: int64 := 5;
  if (a between 1 and 9) { PrintLn("ja"); }
  if (a between 6 and 9) { PrintLn("FEHLER-treffer"); } else { PrintLn("nein"); }
  if (1 between 1 and 9) { PrintLn("rand-unten"); }
  if (9 between 1 and 9) { PrintLn("rand-oben"); }
  if (!(a between 6 and 9)) { PrintLn("negiert"); }
  return 0;
}
LYX

# ── #2810 MF-04 / #2811 MF-04: der linke Operand wird GENAU EINMAL ausgewertet
misst "#2810/#2811 einmalige Auswertung" "1 1" <<'LYX'
var zaehler: int64 := 0;
fn naechster(): int64 { zaehler := zaehler + 1; return 5; }
fn main(): int64 {
  if (naechster() between 1 and 9) { }
  PrintInt(zaehler); PrintLn("");
  zaehler := 0;
  if (naechster() in {4, 5, 6}) { }
  PrintInt(zaehler); PrintLn("");
  return 0;
}
LYX

# ── #2811 in: Zahlen, pchar (INHALTSvergleich) und Konstantenausdruck
misst "#2811 in mit Zahlen, pchar und ConstExpr" "kein-treffer negation pchar const leer" <<'LYX'
con A: int64 := 200;
con B: int64 := 201;
con C: bool := (200 in {A, B});
fn main(): int64 {
  var a: int64 := 5;
  if (a in {1,2,3}) { PrintLn("FEHLER-treffer"); } else { PrintLn("kein-treffer"); }
  if (!(a in {1,2,3})) { PrintLn("negation"); }
  var s: pchar := "DE";
  if (s in {"DE","AT"}) { PrintLn("pchar"); }
  if (C) { PrintLn("const"); }
  if (a in {}) { PrintLn("FEHLER-leer"); } else { PrintLn("leer"); }
  return 0;
}
LYX

# ── #2812 overlaps: beruehrend, getrennt, einschliessende Grenze
misst "#2812 overlaps" "ueberlappt getrennt beruehrt" <<'LYX'
fn main(): int64 {
  if ((1..5) overlaps (3..9)) { PrintLn("ueberlappt"); }
  if ((1..2) overlaps (3..9)) { PrintLn("FEHLER"); } else { PrintLn("getrennt"); }
  if ((1..3) overlaps (3..9)) { PrintLn("beruehrt"); }
  return 0;
}
LYX

# ── #2817 Saettigung: an beiden Grenzen, und ohne Ueberlauf unveraendert
misst "#2817 Saettigungsoperatoren" "9223372036854775807 -9223372036854775808 9223372036854775807 -9223372036854775808 11 -1 12" <<'LYX'
fn main(): int64 {
  var max: int64 := 9223372036854775807;
  var min: int64 := 0 - 9223372036854775807 - 1;
  PrintInt(max +| 10); PrintLn("");
  PrintInt(min -| 10); PrintLn("");
  PrintInt(max *| 3); PrintLn("");
  PrintInt(min *| 3); PrintLn("");
  PrintInt(5 +| 6); PrintLn("");
  PrintInt(5 -| 6); PrintLn("");
  PrintInt(4 *| 3); PrintLn("");
  return 0;
}
LYX

# ── #2820 Rotation: Bits gehen NICHT verloren, Weite modulo 64
misst "#2820 Rotation" "2 -9223372036854775808 1 1 -2" <<'LYX'
fn main(): int64 {
  var a: uint64 := 1;
  PrintInt((a <<< 1) as int64); PrintLn("");
  PrintInt((a >>> 1) as int64); PrintLn("");
  PrintInt((a <<< 64) as int64); PrintLn("");
  PrintInt((a <<< 0) as int64); PrintLn("");
  var b: uint64 := 9223372036854775807;
  PrintInt(((b <<< 1) + 1 - 1) as int64); PrintLn("");
  return 0;
}
LYX

# ── #2821 ?[...]: Element, zu gross, negativ -- je mit `??` aufgefangen
misst "#2821 sicherer Indexzugriff" "12 -1 -1 13" <<'LYX'
fn main(): int64 {
  var a: [4]int64;
  a[0] := 10; a[1] := 11; a[2] := 12; a[3] := 13;
  PrintInt(a?[2] ?? 0 - 1); PrintLn("");
  PrintInt(a?[9] ?? 0 - 1); PrintLn("");
  PrintInt(a?[0 - 1] ?? 0 - 1); PrintLn("");
  PrintInt(a?[3] ?? 0 - 1); PrintLn("");
  return 0;
}
LYX

# ── #2822 Potenz: rechtsassoziativ, 0 ** 0 = 1, f64-Basis, negativer
#    Exponent auf f64 = Kehrwert
misst "#2822 Potenz" "1024 1 512 1 0.250000 1024.000000" <<'LYX'
fn main(): int64 {
  PrintInt(2 ** 10); PrintLn("");
  PrintInt(3 ** 0); PrintLn("");
  PrintInt(2 ** 3 ** 2); PrintLn("");
  PrintInt(0 ** 0); PrintLn("");
  var f: f64 := 2.0;
  PrintF64(f ** (0 - 2));
  PrintF64(f ** 10);
  return 0;
}
LYX

# ── #2832 Richtung und Schrittweite mit `in`; `step` bleibt als Name nutzbar
misst "#2832 downto und step" "22 10 30 5 7" <<'LYX'
fn main(): int64 {
  var s: int64 := 0;
  for i in 1..10 step 3 { s := s + i; }
  PrintInt(s); PrintLn("");
  var t: int64 := 0;
  for i in 10 downto 1 { t := t + 1; }
  PrintInt(t); PrintLn("");
  var u: int64 := 0;
  for i in 10 downto 1 step 2 { u := u + i; }
  PrintInt(u); PrintLn("");
  var v: int64 := 0;
  for i := 0 to 9 step 2 { v := v + 1; }
  PrintInt(v); PrintLn("");
  var step: int64 := 7;
  PrintInt(step); PrintLn("");
  return 0;
}
LYX

# ── Gegenprobe: `**` mit negativem ganzzahligem Exponenten bricht AB.
#    Ein Ersatzwert (0 oder 1) waere hier der stille Fehler.
cat > "$T/neg.lyx" <<'LYX'
fn main(): int64 {
  var e: int64 := 0 - 2;
  PrintInt(2 ** e); PrintLn("");
  return 0;
}
LYX
if timeout 200 "$LYXC" "$T/neg.lyx" -o "$T/neg.x86" >"$T/log" 2>&1; then
  timeout 60 "$T/neg.x86" >"$T/aus" 2>&1
  rc=$?
  if [ "$rc" -ne 0 ] && grep -q "negativem Exponenten" "$T/aus"; then
    pr ok "#2822 negativer Exponent bricht ab (rc=$rc)"
  else
    pr bad "#2822 negativer Exponent bricht ab" "rc=$rc, Ausgabe: $(head -1 "$T/aus")"
  fi
else
  pr bad "#2822 negativer Exponent (uebersetzen)" "$(grep -iE 'error' "$T/log" | head -1)"
fi

# ── Gegenprobe: `step 0` wird GEMELDET, nicht auf 1 verbessert.
cat > "$T/s0.lyx" <<'LYX'
fn main(): int64 {
  for i in 1..3 step 0 { PrintLn("x"); }
  return 0;
}
LYX
if timeout 200 "$LYXC" "$T/s0.lyx" -o "$T/s0.x86" >"$T/log" 2>&1; then
  pr bad "#2832 step 0 wird abgewiesen" "uebersetzte ohne Meldung"
else
  if grep -q "step" "$T/log"; then
    pr ok "#2832 step 0 wird abgewiesen"
  else
    pr bad "#2832 step 0 wird abgewiesen" "andere Meldung: $(head -1 "$T/log")"
  fi
fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
