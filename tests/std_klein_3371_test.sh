#!/usr/bin/env bash
# tests/std_klein_3371_test.sh — #3371: Kleinreste aus #3356, Wert am Erzeugnis gemessen.
#   Hl7AckWrite       outMax wird geprueft: reicht der Puffer nicht, -1 und NICHTS geschrieben
#                     (Kanarienbytes hinter outMax bleiben); genau passend schreibt alles
#   SvgFeColorMatrix  src erscheint als in="..."; SvgFeColorMatrixValues schreibt type=matrix
#                     mit den 20 Werten in der Reihenfolge der Eingabe
#   SvgGradientUserSpace  der benannte Verlauf steht auf userSpaceOnUse, der andere nicht
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
lauf() {
  if (cd "$ROOT" && ( ulimit -v 4000000; "$LYXC" --std-path="$ROOT" "$TMP/$1.lyx" -o "$TMP/$1" ) ) >"$TMP/$1.log" 2>&1; then
    (ulimit -v 4000000; timeout 20 "$TMP/$1" > "$TMP/$1.out" 2>&1)
    return 0
  fi
  echo "compile $1: $(grep -i error "$TMP/$1.log" | head -1)" > "$TMP/$1.out"
  return 1
}

# --- Hl7AckWrite -------------------------------------------------------------
cat > "$TMP/hl7.lyx" <<'LYX'
import std.hl7.core;
import std.alloc;
import std.io;
fn canary(buf: int64, von: int64, bis: int64): int64 {
  var i: int64 := von;
  while (i < bis) { if (peek8(buf + i) != 85) { return 0; } i := i + 1; }
  return 1;
}
fn main(): int64 {
  var body: int64 := "MSH|^~\\&|APP|FAC|RAPP|RFAC|20260101||ADT^A01|C001|P|2.5.1"c as int64;
  var msh: int64 := alloc(HL7_MSH_SIZE);
  Hl7MshParse(body as pchar, 57, msh);
  var big: int64 := alloc(4096);
  var n: int64 := Hl7AckWrite(msh, "AA"c, "OK"c, big, 4096);
  PrintStr("n="); PrintLn(IntToStr(n));
  // zu klein um 1 Byte: -1, kein Byte angeruehrt
  var b1: int64 := alloc(4096);
  var i: int64 := 0;
  while (i < 4096) { poke8(b1 + i, 85); i := i + 1; }
  var r1: int64 := Hl7AckWrite(msh, "AA"c, "OK"c, b1, n - 1);
  PrintStr("zuklein="); PrintLn(IntToStr(r1));
  PrintStr("unberuehrt="); PrintLn(IntToStr(canary(b1, 0, 4096)));
  // genau passend: n Byte, dahinter unberuehrt
  var r2: int64 := Hl7AckWrite(msh, "AA"c, "OK"c, b1, n);
  PrintStr("genau="); PrintLn(IntToStr(r2 - n));
  PrintStr("dahinter="); PrintLn(IntToStr(canary(b1, n, 4096)));
  PrintStr("anfang="); PrintLn(IntToStr(peek8(b1)));
  PrintStr("ende="); PrintLn(IntToStr(peek8(b1 + n - 1)));
  // outMax 0 und Nullpuffer
  PrintStr("null_max="); PrintLn(IntToStr(Hl7AckWrite(msh, "AA"c, 0 as pchar, b1, 0)));
  PrintStr("null_puffer="); PrintLn(IntToStr(Hl7AckWrite(msh, "AA"c, 0 as pchar, 0, 4096)));
  return 0;
}
LYX
if lauf hl7; then
  o="$(cat "$TMP/hl7.out")"
  n=$(echo "$o" | sed -n 's/^n=//p')
  [ "${n:-0}" -ge 60 ] && ok "ACK mit Text OK hat $n Byte" || no "ACK Laenge" "$o"
  echo "$o" | grep -q '^zuklein=-1$' && ok "outMax = n-1: -1" || no "outMax n-1" "$o"
  echo "$o" | grep -q '^unberuehrt=1$' && ok "bei -1 wurde KEIN Byte geschrieben" || no "unberuehrt" "$o"
  echo "$o" | grep -q '^genau=0$' && ok "outMax = n: genau n Byte geschrieben" || no "genau" "$o"
  echo "$o" | grep -q '^dahinter=1$' && ok "hinter dem ACK bleibt der Puffer unberuehrt" || no "dahinter" "$o"
  echo "$o" | grep -q '^anfang=77$' && echo "$o" | grep -q '^ende=13$' && ok "ACK beginnt mit M (77) und endet mit CR (13)" || no "anfang/ende" "$o"
  echo "$o" | grep -q '^null_max=-1$' && echo "$o" | grep -q '^null_puffer=-1$' && ok "outMax 0 und Nullpuffer: -1" || no "null" "$o"
else no "hl7 uebersetzt" "$(cat "$TMP/hl7.out")"; fi

# --- Svg ---------------------------------------------------------------------
cat > "$TMP/svg.lyx" <<'LYX'
import std.svg;
import std.alloc;
import std.io;
fn main(): int64 {
  var doc: int64 := SvgNew(100.0, 100.0);
  var g1: int64 := SvgLinearGradient(doc, "a"c, 0.0, 0.0, 50.0, 0.0);
  SvgGradientStop(doc, g1, 0.0, 1.0, 0.0, 0.0);
  SvgGradientEnd(doc, g1);
  var g2: int64 := SvgRadialGradient(doc, "b"c, 0.5, 0.5, 0.5);
  SvgRadialGradientEnd(doc, g2);
  SvgGradientUserSpace(doc, g1);
  SvgGradientUserSpace(doc, 77);
  var f: int64 := SvgFilterBegin(doc, "f"c, 0.0, 0.0, 1.0, 1.0);
  SvgFeColorMatrix(doc, f, "SourceAlpha"c, SVG_CM_SATURATE, 0.5);
  SvgFeColorMatrix(doc, f, 0 as pchar, SVG_CM_HUE_ROTATE, 90.0);
  var m: int64 := alloc(160);
  var i: int64 := 0;
  while (i < 20) { pokef64(m + i * 8, (i as f64) + 0.5); i := i + 1; }
  PrintStr("mrc="); PrintLn(IntToStr(SvgFeColorMatrixValues(doc, f, "SourceGraphic"c, m)));
  PrintStr("mnull="); PrintLn(IntToStr(SvgFeColorMatrixValues(doc, f, 0 as pchar, 0)));
  SvgFilterEnd(doc);
  Print(SvgToString(doc));
  Print("\n");
  return 0;
}
LYX
if lauf svg; then
  o="$(cat "$TMP/svg.out")"
  echo "$o" | grep -q '^mrc=0$' && echo "$o" | grep -q '^mnull=-1$' && ok "FeColorMatrixValues: 0 bei Erfolg, -1 ohne Matrix" || no "mrc/mnull" "$o"
  echo "$o" | grep -q '<feColorMatrix in="SourceAlpha" type="saturate" values="0.5"/>' && ok "src erscheint als in=\"SourceAlpha\"" || no "src" "$o"
  echo "$o" | grep -q '<feColorMatrix type="hueRotate" values="90' && ok "ohne src: kein in-Attribut" || no "ohne src" "$o"
  exp='values="0.5 1.5 2.5 3.5 4.5 5.5 6.5 7.5 8.5 9.5 10.5 11.5 12.5 13.5 14.5 15.5 16.5 17.5 18.5 19.5"'
  echo "$o" | grep -q "<feColorMatrix in=\"SourceGraphic\" type=\"matrix\" $exp/>" && ok "type=matrix mit den 20 Werten in Eingabereihenfolge" || no "matrix" "$o"
  echo "$o" | grep -q '<linearGradient id="grad0".*gradientUnits="userSpaceOnUse">' && ok "UserSpace: linearGradient grad0 steht auf userSpaceOnUse" || no "userSpace g1" "$o"
  echo "$o" | grep -q '<radialGradient id="grad1".*gradientUnits="objectBoundingBox">' && ok "der andere Verlauf (grad1) bleibt objectBoundingBox" || no "g2 unberuehrt" "$o"
  [ "$(echo "$o" | grep -c 'objectBoundingBox')" = 1 ] && ok "genau ein objectBoundingBox uebrig (unbekannte gid 77 aendert nichts)" || no "Anzahl" "$o"
  echo "$o" | grep -q '</radialGradient>' && echo "$o" | grep -q '<stop offset' && ok "Text hinter der ersetzten Stelle ist heil (stop, radialGradient-Ende)" || no "Rest" "$o"
else no "svg uebersetzt" "$(cat "$TMP/svg.out")"; fi

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
