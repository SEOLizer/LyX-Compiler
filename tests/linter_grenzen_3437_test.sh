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

echo "linter_grenzen_3437: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
