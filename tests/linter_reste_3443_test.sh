#!/usr/bin/env bash
# tests/linter_reste_3443_test.sh -- #3443 (Rest von #3437/#3436/#3224/#3399/#3414).
#
#  * @if: der nicht gewaehlte Zweig wird gelintet (W001 im toten Zweig, Modul-@if
#    ebenso); ein leerer Zweig meldet W007 am Quelltext, auch der gewaehlte.
#    Gegenfall: ein Zweig, der seine Variable liest, schweigt.
#  * W030: `@allow(W030, stil)` vor einer geschuetzten `0 - x`-Stelle schweigt,
#    ein ungeschuetzter Nachbar meldet weiter.
#  * Rueckgabetyp `T` ohne Rueckgabepfad: sema-Fehler wie bei einem konkreten Typ
#    (vorher nur W010); mit Rueckgabe auf allen Pfaden kein Fehler.
#  * @must_use: freie Funktion meldet beim Verwerfen, `discard` schweigt;
#    Methode und extern fn lehnt der Parser ab (Befund: Name und Rc).
#  * #3399 Methode: konstantes Argument gegen den Parameterbereich einer Methode
#    dieser Datei (300 fuer uint8 meldet, 200 schweigt). Importierte Klassen und
#    der Symboltyp einer typisierten `con` bleiben Rest (Issue #3443).
#
# BEIDE SEITEN: zu jeder Meldung der Gegenfall, der schweigen muss.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
T="${TMPDIR:-/tmp}/lr3443.$$"; mkdir -p "$T"; trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

# lint <datei> <code> -> "zeile:code" der Meldungen dieses Codes, sortiert, in $got
lint() { local f="$1" c="$2"; local out
  out="$( ( ulimit -v 8000000; "$LYXC" "$f" --lint-only --warn-all --std-path="$ROOT" 2>&1 ) )"
  got="$(printf '%s\n' "$out" | grep -E "^[^ ]+:[0-9]+: $c " | sed -E "s#^[^:]+:([0-9]+): ($c).*#\1:\2#" | sort -n | tr '\n' ' ')"; }
check() { # name erwartet
  if [ "$got" = "$2" ]; then ok "$1"; else no "$1" "erwartet [$2] bekommen [$got]"; fi; }

# ---- @if: toter Zweig wird gelintet ------------------------------------------
cat > at_tot.lyx <<'EOF'
fn main(): int64 {
  var y: int64 := 1;
  @if (1 == 1) {
    y := y + 1;
  } @else {
    var unused: int64 := 5;
    y := y + 2;
  }
  return y;
}
EOF
lint at_tot.lyx W001
check at_toter_zweig_w001 "6:W001 "

# Gegenfall: der tote Zweig liest seine Variable, also schweigt W001.
cat > at_tot_ok.lyx <<'EOF'
fn main(): int64 {
  var y: int64 := 1;
  @if (1 == 1) {
    y := y + 1;
  } @else {
    var used: int64 := 5;
    y := y + used;
  }
  return y;
}
EOF
lint at_tot_ok.lyx W001
check at_toter_zweig_gelesen_schweigt ""

# ---- @if: leere Zweige -------------------------------------------------------
cat > at_leer.lyx <<'EOF'
fn main(): int64 {
  var y: int64 := 1;
  @if (1 == 0) {
  }
  @if (1 == 1) { y := y + 1; } @else {
  }
  return y;
}
EOF
lint at_leer.lyx W007
check at_leere_zweige_w007 "3:W007 5:W007 "

# Modul-@if: der nicht gewaehlte Zweig enthaelt eine Funktion mit ungelesener Variablen.
cat > at_modul.lyx <<'EOF'
@if (1 == 0) {
  fn tot(): int64 {
    var u: int64 := 1;
    return 0;
  }
} @else {
  fn lebt(): int64 { return 2; }
}
fn main(): int64 { return lebt(); }
EOF
lint at_modul.lyx W001
check at_modul_toter_zweig_w001 "3:W001 "

# ---- W030: @allow vor einer geschuetzten Stelle ----------------------------
cat > w030.lyx <<'EOF'
fn geschuetzt(r: int64): int64 {
  if (r == 0 - 9223372036854775807 - 1) { return 0; }
  @allow(W030, stil)
  if (r < 0) { return 0 - r; }
  return r;
}
fn ungeschuetzt(r: int64): int64 {
  if (r < 0) { return 0 - r; }
  return r;
}
fn main(): int64 { return geschuetzt(1) + ungeschuetzt(2); }
EOF
lint w030.lyx W030
check w030_allow_schweigt_nachbar_meldet "8:W030 "

# ---- Rueckgabetyp T -----------------------------------------------------------
cat > tret_t.lyx <<'EOF'
fn g<T>(x: T): T {
  var y: int64 := 1;
}
fn main(): int64 { var r: int64 := g(3); return r; }
EOF
out="$( ( ulimit -v 8000000; "$LYXC" tret_t.lyx --lint-only --std-path="$ROOT" 2>&1 ) )"
# #3484: T ohne return ist ein sema-Fehler.
if printf '%s\n' "$out" | grep -q "sema error (line 1): Funktion ohne return"; then ok "tret_t_ohne_return_fehler"; else no "tret_t_ohne_return_fehler" "$out"; fi

cat > tret_ok.lyx <<'EOF'
fn h<T>(x: T): T {
  return x;
}
fn main(): int64 { return h(3); }
EOF
out="$( ( ulimit -v 8000000; "$LYXC" tret_ok.lyx --lint-only --std-path="$ROOT" 2>&1 ) )"
if printf '%s\n' "$out" | grep -q "ohne return"; then no "tret_mit_return_schweigt" "Fehlalarm: $out"; else ok "tret_mit_return_schweigt"; fi

# ---- @must_use ----------------------------------------------------------------
cat > mu_frei.lyx <<'EOF'
@must_use fn f(): int64 { return 1; }
fn main(): int64 { f(); return 0; }
EOF
out="$( ( ulimit -v 8000000; "$LYXC" mu_frei.lyx --lint-only --std-path="$ROOT" 2>&1 ) )"
if printf '%s\n' "$out" | grep -q "Rueckgabewert von @must_use wird verworfen"; then ok "must_use_frei_verworfen_meldet"; else no "must_use_frei_verworfen_meldet" "$out"; fi

cat > mu_discard.lyx <<'EOF'
@must_use fn f(): int64 { return 1; }
fn main(): int64 { discard f(); return 0; }
EOF
out="$( ( ulimit -v 8000000; "$LYXC" mu_discard.lyx --lint-only --std-path="$ROOT" 2>&1 ) )"
if printf '%s\n' "$out" | grep -q "must_use"; then no "must_use_discard_schweigt" "$out"; else ok "must_use_discard_schweigt"; fi

cat > mu_methode.lyx <<'EOF'
type S = class {
  x: int64;
  @must_use fn m(): int64 { return 1; }
}
fn main(): int64 { return 0; }
EOF
out="$( ( ulimit -v 8000000; "$LYXC" mu_methode.lyx --lint-only --std-path="$ROOT" 2>&1 ) )"
if printf '%s\n' "$out" | grep -q "nur an einer freien Funktion (fn) zulaessig, nicht an einer Methode"; then ok "must_use_methode_abgelehnt"; else no "must_use_methode_abgelehnt" "$out"; fi

cat > mu_extern.lyx <<'EOF'
@must_use extern fn ext(): int64;
fn main(): int64 { return 0; }
EOF
out="$( ( ulimit -v 8000000; "$LYXC" mu_extern.lyx --lint-only --std-path="$ROOT" 2>&1 ) )"
if printf '%s\n' "$out" | grep -q "nur an einer freien Funktion (fn) zulaessig"; then ok "must_use_extern_abgelehnt"; else no "must_use_extern_abgelehnt" "$out"; fi

# ---- #3399 Methode -----------------------------------------------------------
cat > mb.lyx <<'EOF'
type S = class {
  x: int64;
  fn m(a: uint8): int64 { return a as int64; }
}
fn main(): int64 {
  var s: S := new S();
  var r1: int64 := s.m(300);
  var r2: int64 := s.m(200);
  return r1 + r2;
}
EOF
out="$( ( ulimit -v 8000000; "$LYXC" mb.lyx --lint-only --std-path="$ROOT" 2>&1 ) )"
n="$(printf '%s\n' "$out" | grep -c "#3399")"
zeile="$(printf '%s\n' "$out" | grep "#3399" | sed -E 's#^warning\(line ([0-9]+)\):.*#\1#')"
if [ "$n" = "1" ] && [ "$zeile" = "7" ]; then ok "methode_bereich_meldet_nur_300"; else no "methode_bereich_meldet_nur_300" "n=$n zeile=$zeile: $out"; fi

# ---- #3823: toter @if-Zweig einer Unit darf beim Linten nichts im Hauptmodul treffen
{ echo 'unit totu;'; echo '@if (1 == 0) {'
  for i in $(seq 1 12); do echo "  pub fn tot$i(): int64 { var loc$i: int64 := $i; return 0; }"; done
  echo '} @else {'; echo '  pub fn lebt(): int64 { return 2; }'; echo '}'; } > totu.lyx
{ echo 'import totu;'
  for i in $(seq 1 40); do echo "fn g_$i(x: int64): int64 { var y: int64 := x + $i; return y; }"; done
  echo 'fn main(): int64 {'; echo '  var s: int64 := lebt();'
  for i in $(seq 1 40); do echo "  s := s + g_$i(1);"; done
  echo '  PrintInt(s); PrintLn(""c);'; echo '  return 0;'; echo '}'; } > totm.lyx
( ulimit -v 8000000; "$LYXC" totm.lyx --std-path="$ROOT" -I . --lint -o totm >totm.log 2>&1 )
out="$(./totm 2>&1)"
if [ "$out" = "862" ]; then ok "toter_unit_zweig_linten_aendert_code_nicht"; else no "toter_unit_zweig_linten_aendert_code_nicht" "erwartet 862, bekommen $out"; fi

echo "linter_reste_3443: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
