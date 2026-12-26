#!/usr/bin/env bash
# tests/dec_herkunft_test.sh — #3691: Referenzbildung, Herkunft, Bereich und
# Effekte von @decision(exact). Negativ je Code, daneben die Positivfaelle.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }

# unit <datei> <profil> <rumpf-von-degrees> <programm>
unit() {
  { printf 'import std.io;\ntype Raw = int64 range -1000..1000;\n\n@accuracy(abs: 0.000001, rel: 0.0)\n@numeric(%s)\nfn degrees(raw: Raw): f64 {\n%s\n}\n' "$2" "$3"
    printf '%s\n' "$4"; } > "$1"
}
P53='mode: precision, bits: 53'
ZEHNTEL='  var x: num := raw as num;
  var d: num := 10;
  return (x / d) as f64;'
STELLE='@decision(exact) if (degrees(raw) >= 20.3) { PrintInt(1); }'
MAIN="fn main(): int64 { var v: int64 := 203; var raw: Raw := v; $STELLE return 0; }"

# abgewiesen <name> <code> <profil> <rumpf> <programm>
abgewiesen() {
  unit "$TMP/n.lyx" "$3" "$4" "$5"; rm -f "$TMP/aus"
  local out; out="$("$LYXC" "$TMP/n.lyx" --std-path="$ROOT" -o "$TMP/aus" 2>&1)"; local rc=$?
  if [ $rc -ne 0 ] && grep -q "$2" <<<"$out" && [ ! -e "$TMP/aus" ]; then ok "$1 -> $2"
  else no "$1" "rc=$rc $(grep -E 'error|DEC|NUM' <<<"$out" | head -4)"; fi
}

abgewiesen "gespeicherter f64-Wert"   DEC002 "$P53" "$ZEHNTEL" \
  "fn main(): int64 { var raw: Raw := 203; var d: f64 := degrees(raw); @decision(exact) if (d >= 20.3) { } return 0; }"
abgewiesen "Zwischenrundung f32"      NUM006 "$P53" '  var x: num := raw as num;
  var y: f32 := (x / 10) as f32;
  return y as f64;' "$MAIN"
abgewiesen "Zwischenrundung: DEC nennt die Stelle" '@decision-Vergleich' "$P53" '  var y: f32 := (raw as num) as f32;
  return y as f64;' "$MAIN"
abgewiesen "Produkt zweier Variablen" DEC003 "$P53" '  var x: num := raw as num;
  return (x * x / 10) as f64;' "$MAIN"
abgewiesen "unbenutztes Produkt"      DEC003 "$P53" '  var x: num := raw as num;
  var u: num := x * x;
  return (x / 10) as f64;' "$MAIN"
abgewiesen "Divisor wird null"        DEC005 "$P53" '  var x: num := raw as num;
  var u: num := 1 / (x - 5);
  return (x / 10) as f64;' "$MAIN"
abgewiesen "veraenderlicher Divisor"  DEC003 "$P53" '  var x: num := raw as num;
  var u: num := 1 / (x + 2000);
  return (x / 10) as f64;' "$MAIN"
abgewiesen "adaptives Profil"         DEC007 'mode: adaptive, bits: 24, max_bits: 53' "$ZEHNTEL" "$MAIN"
abgewiesen "precision 24"             NUM003 'mode: precision, bits: 24' "$ZEHNTEL" "$MAIN"
abgewiesen "keine num-Funktion"       DEC002 "$P53" "$ZEHNTEL" \
  "fn halb(raw: Raw): f64 { return (raw as f64) / 10.0; }
fn main(): int64 { var raw: Raw := 203; @decision(exact) if (halb(raw) >= 20.3) { } return 0; }"
abgewiesen "globaler Wert"            DEC002 "$P53" "$ZEHNTEL" \
  "var g: Raw := 203;
fn main(): int64 { @decision(exact) if (degrees(g) >= 20.3) { } return 0; }"
abgewiesen "int64 = 5000 ohne Bereich" DEC004 "$P53" "$ZEHNTEL" \
  "fn main(): int64 { var raw: int64 := 5000; $STELLE return 0; }"
abgewiesen "weiterer Typ int16"       DEC004 "$P53" "$ZEHNTEL" \
  "fn main(): int64 { var raw: int16 := 203; $STELLE return 0; }"
abgewiesen "ohne Startwert"           DEC004 "$P53" "$ZEHNTEL" \
  "fn main(): int64 { var raw: Raw; $STELLE return 0; }"
abgewiesen "volatile Zugriff"         DEC004 "$P53" "$ZEHNTEL" \
  "fn main(): int64 { @volatile var raw: Raw := 203; $STELLE return 0; }"
abgewiesen "Adresse genommen"         DEC004 "$P53" "$ZEHNTEL" \
  "fn main(): int64 { var raw: Raw := 203; var p: ^Raw := @raw; p^ := 5000; $STELLE return 0; }"
abgewiesen "Adresse spaeter in der Schleife" DEC004 "$P53" "$ZEHNTEL" \
  "fn main(): int64 { var raw: Raw := 203; var i: int64 := 0; while (i < 2) { $STELLE var p: ^Raw := @raw; p^ := 5000; i := i + 1; } return 0; }"
abgewiesen "asm im Bereich"           DEC004 "$P53" "$ZEHNTEL" \
  "fn main(): int64 { var raw: Raw := 203; asm { \"nop\" } $STELLE return 0; }"
abgewiesen "Lambda-Parameter"         DEC00 "$P53" "$ZEHNTEL" \
  "fn main(): int64 { var k: fn(Raw): int64 := fn(raw: Raw): int64 { $STELLE return 0; }; return k(1); }"
abgewiesen "@flight_crit"             'DEC007: @decision: Attribut' "$P53" "$ZEHNTEL" \
  "@flight_crit fn f(raw: Raw) { $STELLE }
fn main(): int64 { f(203); return 0; }"
for at in '@dal(A)' '@integrity(mode: software_lockstep)'; do
  abgewiesen "$at" 'DEC007: @decision: Attribut' "$P53" "$ZEHNTEL" \
    "$at fn f(raw: Raw) { $STELLE }
fn main(): int64 { f(203); return 0; }"
done
abgewiesen "@redundant Argument" 'DEC007: @decision: @redundant Argument' "$P53" "$ZEHNTEL" \
  "fn main(): int64 { @redundant var raw: Raw := 203; $STELLE return 0; }"
abgewiesen "int8 gegen engeren Parameter" DEC004 "$P53" "$ZEHNTEL" \
  "type Klein = int64 range -10..10;
@accuracy(abs: 0.000001, rel: 0.0)
@numeric(mode: precision, bits: 53)
fn k(x: Klein): f64 { return (x as num) as f64; }
fn main(): int64 { var raw: int8 := 3; @decision(exact) if (k(raw) >= 1) { } return 0; }"
abgewiesen "Schwelle mit 401 Ziffern" DEC006 "$P53" "$ZEHNTEL" \
  "fn main(): int64 { var raw: Raw := 203; @decision(exact) if (degrees(raw) >= 1.$(printf '0%.0s' $(seq 400))) { } return 0; }"

# Positivfaelle: alle Pruefungen bestanden (Laufzeitverhalten in dec_lauf_test.sh).
angenommen() { # <name> <programm>
  unit "$TMP/p.lyx" "$P53" "$ZEHNTEL" "$2"
  rm -f "$TMP/aus"
  local out; out="$("$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/aus" 2>&1)"
  local lauf=""; [ -x "$TMP/aus" ] && lauf="$("$TMP/aus" 2>&1)"
  if [ "${lauf:0:1}" = "${3:-1}" ]; then ok "$1"; else no "$1" "lauf='$lauf' $(grep -E 'error|DEC' <<<"$out" | head -4)"; fi
}
angenommen "lokaler Bereichswert"  "$MAIN"
angenommen "Parameter"             "fn f(raw: Raw) { $STELLE }
fn main(): int64 { f(203); return 0; }"
angenommen "Methodenparameter"     "type K = class {
  x: int64;
  fn f(raw: Raw) { $STELLE }
};
fn main(): int64 { var k: K := new K(); k.f(203); return 0; }"
angenommen "schmaler Typ int8"     "fn main(): int64 { var raw: int8 := 100; $STELLE PrintInt(2); return 0; }" 2
angenommen "Pruefung als Abhilfe"  "fn main(): int64 { var v: int64 := 5000; var raw: Raw := v; $STELLE return 0; }" B

# Importierter Bereichstyp (nie ohne Bereich weiter) und Stelle in einer importierten Unit.
printf 'unit typen;\npub type Fremd = int64 range -10..10;\n' > "$TMP/typen.lyx"
unit "$TMP/n.lyx" "$P53" "$ZEHNTEL" 'import typen;
fn main(): int64 { var v: int64 := 3; var raw: Fremd := v; @decision(exact) if (degrees(raw) >= 1) { } return 0; }'
out="$(cd "$TMP" && "$LYXC" n.lyx --std-path="$ROOT" -I "$TMP" -o aus 2>&1)"
if grep -q DEC006 <<<"$out"; then ok "importierter Bereichstyp -> DEC006"; else no "importierter Bereichstyp" "$(grep -E 'error|DEC' <<<"$out" | head -3)"; fi
printf 'unit mitstelle;\npub fn f(r: int64) { @decision(exact) if (g(r) >= 1) { } }\n' > "$TMP/mitstelle.lyx"
printf 'import mitstelle;\nfn main(): int64 { f(1); return 0; }\n' > "$TMP/n.lyx"
out="$(cd "$TMP" && "$LYXC" n.lyx --std-path="$ROOT" -I "$TMP" -o aus 2>&1)"
if grep -q DEC007 <<<"$out"; then ok "Stelle in importierter Unit -> DEC007"; else no "importierte Unit" "$(grep -E 'error|DEC' <<<"$out" | head -3)"; fi

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
