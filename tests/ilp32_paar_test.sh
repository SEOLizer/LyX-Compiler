#!/usr/bin/env bash
# tests/ilp32_paar_test.sh — #2552: 64-Bit-Arithmetik als Registerpaar (src/ir/paar32.lyx).
#
# Gemessen wird der WERT, nicht die Herkunft: jede Operation des Paarmodells
# wird fuer alle Paare aus Randwerten und Zufallswerten berechnet und mit dem
# nativen int64-Ergebnis des x86-64-Hosts verglichen. Das Paarmodell nutzt nur
# Limbs unter 2^32; ein Fehler in Uebertrag, Ausleihe, Schub oder Division
# zeigt sich als Abweichung im Zaehler, nicht als Syntaxfehler.
#
# Zaehler (je Operation Vergleiche und Abweichungen):
#   0 add  1 sub  2 neg  3 mul (untere 64 Bit)
#   4 shl  5 shr (logisch)  6 sar  (n = 0..63)
#   7 ult (vorzeichenlos)  8 slt (vorzeichenbehaftet)
#   9 udivmod: q*b + r == a und r < b (vorzeichenlos)
#  10 sdivmod Quotient gegen native `/`
#  11 sdivmod Rest gegen native `%`
# Nicht abgedeckt: INT64_MIN / -1 (x86 trappt dort; das Modell liefert den
# Wrap-Wert, das wird hier nicht gemessen).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS: $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL: $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/p.lyx" <<'EOS'
import src.std.io;
import src.ir.paar32;

con TM32: int64 := 4294967295;
con TT32: int64 := 4294967296;
con TH31: int64 := 2147483648;
con TMIN: int64 := 0 - 9223372036854775807 - 1;

// Paar -> native int64 (Hi-Wort mit Vorzeichen).
fn tNatZu(p: int64): int64 {
  var lo: int64 := pLo(p);
  var hi: int64 := pHi(p);
  if (hi >= TH31) { return (hi - TT32) * TT32 + lo; }
  return hi * TT32 + lo;
}

// native int64 -> Paar.
fn tSetzeNat(p: int64, v: int64) {
  pSetze(p, v & TM32, (v >> 32) & TM32);
}

fn tRnd16(st: int64): int64 {
  var s: int64 := peek32(st);
  s := (s * 1103515245 + 12345) & 2147483647;
  poke32(st, s);
  return s >> 15;
}

fn tRnd32(st: int64): int64 {
  var a: int64 := tRnd16(st);
  var b: int64 := tRnd16(st);
  return (a << 16) | b;
}

// Gleichheit beider Limbs.
fn tGleich(r: int64, e: int64): int64 {
  if (pLo(r) == pLo(e) && pHi(r) == pHi(e)) { return 1; }
  return 0;
}

// Zaehler i: Vergleiche bei cnt + i*8, Abweichungen bei cnt + i*8 + 4.
fn tZaehle(cnt: int64, i: int64, gleich: int64) {
  poke32(cnt + i * 8, peek32(cnt + i * 8) + 1);
  if (gleich == 0) {
    poke32(cnt + i * 8 + 4, peek32(cnt + i * 8 + 4) + 1);
  }
}

// Logischer Rechtsschub im nativen Wert. n == 0 gesondert, weil -1 << 64 nicht definiert ist.
fn tNatShr(a: int64, n: int64): int64 {
  if (n == 0) { return a; }
  return (a >> n) & ~((0 - 1) << (64 - n));
}

fn main(): int64 {
  var st: int64 := alloc(8);
  poke32(st, 20260612);
  var cnt: int64 := alloc(13 * 8);
  var i: int64 := 0;
  while (i < 13 * 2) { poke32(cnt + i * 4, 0); i := i + 1; }
  var e: int64 := alloc(8);
  var r: int64 := alloc(8);
  var q: int64 := alloc(8);
  var rem: int64 := alloc(8);
  var t: int64 := alloc(8);
  var sc: int64 := alloc(32);

  var n: int64 := 320;
  var vals: int64 := alloc(n * 8);

  // Randwerte: Limb-Grenzen, Vorzeichenwechsel, Zahlen aus #2652.
  var edge: int64 := 24;
  var k: int64 := 0;
  while (k < edge) {
    var w: int64 := 0;
    if (k == 1) { w := 1; }
    if (k == 2) { w := 2; }
    if (k == 3) { w := 3; }
    if (k == 4) { w := TM32; }
    if (k == 5) { w := TT32; }
    if (k == 6) { w := TH31; }
    if (k == 7) { w := TH31 - 1; }
    if (k == 8) { w := TT32 + TM32; }
    if (k == 9) { w := 9223372036854775807; }
    if (k == 10) { w := TMIN; }
    if (k == 11) { w := 0 - 1; }
    if (k == 12) { w := 0 - 2; }
    if (k == 13) { w := 1099511627776; }
    if (k == 14) { w := 0 - 4294967296; }
    if (k == 15) { w := 6156384499570790705; }
    if (k == 16) { w := 4392601989105751763; }
    if (k == 17) { w := 0 - 6156384499570790705; }
    if (k == 18) { w := 31; }
    if (k == 19) { w := 63; }
    if (k == 20) { w := 32; }
    if (k == 21) { w := 0 - 4294967295; }
    if (k == 22) { w := 7; }
    if (k == 23) { w := TH31 + 1; }
    tSetzeNat(vals + k * 8, w);
    k := k + 1;
  }
  // Zufallswerte mit voller 32-Bit-Breite je Limb
  while (k < n) {
    var hi: int64 := tRnd32(st);
    var lo: int64 := tRnd32(st);
    pSetze(vals + k * 8, lo, hi);
    k := k + 1;
  }

  i := 0;
  while (i < n) {
    var j: int64 := 0;
    while (j < n) {
      var a: int64 := vals + i * 8;
      var b: int64 := vals + j * 8;
      var na: int64 := tNatZu(a);
      var nb: int64 := tNatZu(b);
      var sh: int64 := pLo(b) & 63;

      pAdd(r, a, b); tSetzeNat(e, na + nb);
      tZaehle(cnt, 0, tGleich(r, e));
      pSub(r, a, b); tSetzeNat(e, na - nb);
      tZaehle(cnt, 1, tGleich(r, e));
      pNeg(r, a); tSetzeNat(e, 0 - na);
      tZaehle(cnt, 2, tGleich(r, e));
      pMul(r, a, b); tSetzeNat(e, na * nb);
      tZaehle(cnt, 3, tGleich(r, e));

      pShl(r, a, sh); tSetzeNat(e, na << sh);
      tZaehle(cnt, 4, tGleich(r, e));
      pShr(r, a, sh); tSetzeNat(e, tNatShr(na, sh));
      tZaehle(cnt, 5, tGleich(r, e));
      pSar(r, a, sh); tSetzeNat(e, na >> sh);
      tZaehle(cnt, 6, tGleich(r, e));

      var ult: int64 := 0;
      if ((na as uint64) < (nb as uint64)) { ult := 1; }
      var slt: int64 := 0;
      if (na < nb) { slt := 1; }
      tZaehle(cnt, 7, pUlt(a, b) == ult);
      tZaehle(cnt, 8, pSlt(a, b) == slt);

      if (nb != 0 && !(na == TMIN && nb == 0 - 1)) {
        // vorzeichenlos: q*b + r == a und r < b
        pUDivMod(q, rem, a, b);
        pMul(t, q, b);
        pAdd(t, t, rem);
        var ueber: int64 := 1;
        if (pUlt(rem, b) == 0) { ueber := 0; }
        tZaehle(cnt, 9, tGleich(t, a) * ueber);

        // vorzeichenbehaftet gegen native / und %
        pSDivMod(q, rem, a, b, sc);
        tSetzeNat(e, na / nb);
        tZaehle(cnt, 10, tGleich(q, e));
        tSetzeNat(e, na % nb);
        tZaehle(cnt, 11, tGleich(rem, e));
      }
      j := j + 1;
    }
    i := i + 1;
  }

  var gesamt: int64 := 0;
  var fehl: int64 := 0;
  var o: int64 := 0;
  while (o < 12) {
    gesamt := gesamt + peek32(cnt + o * 8);
    fehl := fehl + peek32(cnt + o * 8 + 4);
    o := o + 1;
  }
  Print("PRUEFUNGEN "); Print(IntToStr(gesamt)); PrintLn();
  Print("ABWEICHUNGEN "); Print(IntToStr(fehl)); PrintLn();
  if (fehl == 0 && gesamt > 0) { Print("ERGEBNIS OK"); PrintLn(); return 0; }
  Print("ERGEBNIS ABWEICHUNG"); PrintLn();
  return 1;
}
EOS

# Mit ulimit -v gegen einen fehlerhaften Lauf absichern (CLAUDE.md: neuer Code unter ulimit).
( ulimit -v 4000000
  "$LYXC" --std-path="$ROOT" "$TMP/p.lyx" -o "$TMP/p" >"$TMP/bau.log" 2>&1 ) && bau=0 || bau=$?
if [ "$bau" -ne 0 ]; then
  nok "Uebersetzung schlug fehl (rc $bau): $(head -3 "$TMP/bau.log")"
else
  ok "Uebersetzung der Paararithmetik"
  out="$(cd "$TMP" && ulimit -v 4000000 && timeout 300 ./p 2>&1)"; lauf=$?
  echo "$out" | sed 's/^/  | /'
  [ "$lauf" -eq 0 ] && ok "Lauf rc 0" || nok "Lauf rc $lauf"
  echo "$out" | grep >/dev/null -c '^ERGEBNIS OK$' && ok "alle Vergleiche gegen den x86-64-Wert gleich" \
    || nok "Abweichungen gegen den nativen Wert"
fi

echo "---"
echo "$PASS PASS / $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
