#!/usr/bin/env bash
# tests/sema_importklasse_3485_test.sh — #3485: (1) konstante Argumente an Konstruktor,
# Methode und freie Funktion einer IMPORTIERTEN Einheit werden gegen die Parameterbreite
# geprueft (Warnung #3399, wie in derselben Datei). (2) Der Symboltyp einer typisierten
# con ist ihre Typangabe: `var k: int8 := K` mit `con K: uint16` meldet die Verengung (#3405).
# Beide Seiten: passende Werte und Bitmuster bleiben still.
set -uo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1"; FAIL=$((FAIL+1)); }

cat > "$TMP/lib3485.lyx" <<'EOF2'
unit lib3485;
pub type C = class {
  v: int64;
  fn Create(x: uint8) { self.v := x; }
  fn Setze(a: int64, b: int8) { self.v := a + b; }
};
pub fn Frei(a: uint16): int64 { return a; }
EOF2
# zaehle <rumpf> <marke>: Zahl der Meldungen mit dieser Marke
zaehle() {
  printf 'import lib3485;\ncon K: uint16 := 7;\nfn main(): int64 {\n  var c: C := new C(1);\n  %s\n  return 0;\n}\n' "$1" > "$TMP/m.lyx"
  rm -f "$TMP/m"
  ( cd "$TMP" && "$LYXC" --std-path="$ROOT" -I . m.lyx -o m ) >"$TMP/log" 2>&1
  if [ ! -x "$TMP/m" ]; then echo "baut-nicht: $(grep -a -m2 error "$TMP/log")"; return; fi
  grep -a '^warning' "$TMP/log" | grep -c "$2"
}
pruefe() {  # pruefe <name> <rumpf> <marke> <soll>
  local n; n="$(zaehle "$2" "$3")"
  [ "$n" = "$4" ] && ok "$1" || nok "$1: $n statt $4 Meldungen ($3)"
}
pruefe "Konstruktor new C(300)"          'var d: C := new C(300);'                    '#3399' 1
pruefe "Konstruktor new C(255) still"    'var d: C := new C(255);'                    '#3399' 0
pruefe "Methode Setze(1, 300)"           'c.Setze(1, 300);'                           '#3399' 1
pruefe "Methode Setze(70000, 0xFF) still" 'c.Setze(70000, 0xFF);'                     '#3399' 0
pruefe "freie Funktion Frei(70000)"      'var a: int64 := Frei(70000);'               '#3399' 1
pruefe "freie Funktion Frei(65535) still" 'var a: int64 := Frei(65535);'              '#3399' 0
pruefe "con uint16 -> int8 meldet"       'var k: int8 := K;'                          '#3405' 1
pruefe "con uint16 -> uint16 still"      'var k: uint16 := K;'                        '#3405' 0
pruefe "con uint16 -> int32 still"       'var k: int32 := K;'                         '#3405' 0

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
