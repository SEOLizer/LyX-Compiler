#!/usr/bin/env bash
# tests/linter_grenzen_3437_test.sh -- #3437 Punkte 7 und 9: Grenzproben des Linters,
# die der Mutationslauf (tools/lint_mutation.sh) als ungemessen zeigte, und die
# zwei Luecken, die die Sichtung gefunden hat (W023 bei Rotation, W030 im else-Zweig).
#
#  * @allow: nur die Zielzeile schweigt, derselbe Name an der Nachbarstelle und ein
#    anderer Code an derselben Stelle melden weiter (Mutanten `==`->`!=` in
#    lnt_allowed; Grenzen `>=`/`<=` der Zeilenspanne).
#  * 140 ungelesene Lokale in EINER Funktion: alle 140 melden W001 an ihrer Zeile.
#    Die Mutante `>=` -> `>` beim Wachstum der Variablentabelle (128) laesst den
#    Puffer ueberlaufen; das Ergebnis misst, ob die Zeilen stimmen.
#  * W023: `<<<` und `>>>` mit Zaehler ausserhalb 0..63 melden; `<<< 63` nicht.
#  * W030: `0 - x` im else-Zweig von `if (x >= 0)` meldet (x ist dort negativ);
#    im then-Zweig nicht; `0 - y` mit anderem Namen im else-Zweig nicht.
#
# BEIDE SEITEN: zu jeder Meldung der Gegenfall, der schweigen muss.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
T="${TMPDIR:-/tmp}/lgr3437.$$"; mkdir -p "$T"; trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

# lint <datei> <code> -> "zeile:code" der Meldungen dieses Codes, sortiert, in $got
lint() { local f="$1" c="$2"; local out
  out="$( ( ulimit -v 8000000; "$LYXC" "$f" --lint-only --warn-all --std-path="$ROOT" 2>&1 >/dev/null ) )"
  got="$(printf '%s\n' "$out" | grep -E "^[^ ]+:[0-9]+: $c " | sed -E "s#^[^:]+:([0-9]+): ($c).*#\1:\2#" | sort -n | tr '\n' ' ')"; }
check() { # name erwartet
  if [ "$got" = "$2" ]; then ok "$1"; else no "$1" "erwartet [$2] bekommen [$got]"; fi; }

# ---- @allow: Zeilenspanne, Code, Nachbarstelle --------------------------------
cat > allow.lyx <<'EOF'
fn main(): int64 {
  @allow(W008)
  var u: int64 := 0;
  @allow(W001)
  var w: int64 := 0;
  var v: int64 := 0;
  return 0;
}
EOF
lint allow.lyx W001
check allow_w001_nur_zielstelle "3:W001 6:W001 "

cat > allow2.lyx <<'EOF'
fn main(): int64 {
  @allow(W001)
  var u: int64 := 0;
  var v: int64 := 0;
  @allow(W001)
  var w: int64 := 0;
  return 0;
}
EOF
lint allow2.lyx W001
check allow_zwei_stellen_unabhaengig "4:W001 "

# ---- 140 Lokale in einer Funktion -------------------------------------------
{ echo "fn main(): int64 {"; for i in $(seq 1 140); do echo "  var v$i: int64 := $i;"; done; echo "  return 0;"; echo "}"; } > many.lyx
lint many.lyx W001
exp=""; for i in $(seq 2 141); do exp="$exp$i:W001 "; done
check lokale_140_alle_gemeldet "$exp"

# ---- W023: Rotation -----------------------------------------------------------
cat > rot.lyx <<'EOF'
fn g(x: int64): int64 {
  var a: int64 := x <<< 64;
  var b: int64 := x >>> 70;
  var c: int64 := x <<< 63;
  var d: int64 := x << 64;
  return a + b + c + d;
}
fn main(): int64 {
  return g(1);
}
EOF
lint rot.lyx W023
check rot_zaehler_ausserhalb_0_63 "2:W023 3:W023 5:W023 "

# ---- W030: else-Zweig von `if (x >= 0)` ----------------------------------------
cat > abs.lyx <<'EOF'
fn h(x: int64, y: int64): int64 {
  var r: int64 := 0;
  if (x >= 0) { r := 0 - x; }
  if (x >= 0) { r := 1; } else { r := 0 - x; }
  if (x >= 0) { r := 1; } else { r := 0 - y; }
  if (x < 0) { r := 0 - x; }
  return r;
}
fn main(): int64 {
  return h(1, 2);
}
EOF
lint abs.lyx W030
# Zeile 3: then-Zweig von `x >= 0` schweigt. Zeile 4: else-Zweig meldet.
# Zeile 5: else-Zweig mit anderem Namen (y) schweigt. Zeile 6: then-Zweig von `x < 0` meldet.
check w030_else_und_then "4:W030 6:W030 "

# ---- Punkt 1: W002 bei Lesezugriff im match-Scrutinee und im try-Rumpf ----------
# Gemessen: kein Fehlalarm. Positiv: ungelesener Parameter. Negativ: beide Lesestellen.
cat > w002.lyx <<'EOF'
fn m(p: int64, u: int64): int64 {
  match p {
    case 1 => { return 10; }
    case _ => { return 20; }
  }
}
fn t(q: int64): int64 {
  try { throw q; } catch (e: int64) { return 0; }
  return 1;
}
fn main(): int64 { return m(1, 2) + t(3); }
EOF
lint w002.lyx W002
check w002_match_try_lesen "1:W002 "

# ---- Punkt 2: W009 bei Feld-, Element- und Schleifenschreiben -----------------
cat > w009.lyx <<'EOF'
type K = struct { f: int64; }
fn main(): int64 {
  var k: K;
  var arr: int64[2];
  var nie: int64 := 3;
  k.f := 5;
  arr[0] := 1;
  for i in range(0, 2) { PrintLn("x"); }
  return k.f + arr[0] + nie;
}
EOF
lint w009.lyx W009
check w009_feld_element_schleife "5:W009 "

# ---- Punkt 4 (Rest): @if-Zweig wird nicht gelintet; hier nur der Gegenfall --
# Ein Zeilenvermerk-freier Block mit Kommentar schweigt (Punkt 5).
cat > w007.lyx <<'EOF'
fn g(x: int64): int64 {
  if (x > 0) { // x
  }
  if (x > 1) { }
  return x;
}
fn main(): int64 { return g(1); }
EOF
lint w007.lyx W007
check w007_kommentar_schweigt_leer_meldet "4:W007 "

# ---- Punkt 8: asm-out-Operand schreibt; in-Operand liest -------------------
cat > asm.lyx <<'EOF'
fn a1(): int64 {
  var a: int64 := 1;
  var b: int64 := 0;
  asm { "nop" : out("rbx", b) : in("rbx", a) }
  return b;
}
fn main(): int64 { return a1(); }
EOF
lint asm.lyx W009
check asm_out_schreibt_nicht_W009 "2:W009 "

# ---- Punkt 3: genau eine sema-Meldung je Methode ohne return --------------------
cat > mth.lyx <<'EOF'
type S = class {
  x: int64;
  fn Nicht(a: int64): int64 {
    var y: int64 := a;
  }
}
fn main(): int64 { return 0; }
EOF
n="$("$LYXC" mth.lyx --lint-only --std-path="$ROOT" 2>&1 >/dev/null | grep -c 'ohne return')"
if [ "$n" = "1" ]; then ok "methode_ohne_return_genau_eine_meldung"; else no "methode_ohne_return_genau_eine_meldung" "$n Meldungen"; fi

# ---- Punkt 3 (Gegenfall): `discard` schweigt in W033 -----------------------------
cat > dis.lyx <<'EOF'
import src.std.alloc;
fn main(): int64 {
  alloc(8);
  discard alloc(8);
  return 0;
}
EOF
lint dis.lyx W033
check w033_discard_schweigt "3:W033 "

echo "linter_grenzen_3437: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
