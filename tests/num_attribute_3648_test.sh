#!/usr/bin/env bash
# tests/num_attribute_3648_test.sh — #3648: num, @accuracy, @numeric werden
# gelesen und — solange KEIN Rechenweg freigegeben ist — laut abgewiesen.
# Geprüft wird je Fall die Meldung, rc != 0 UND dass kein Erzeugnis entsteht.
# NUM-03 (erster freigegebener Weg) muss die NUM005-Fälle hier umstellen.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: ${2:-}"; FAIL=$((FAIL+1)); }
MAIN='fn main(): int64 { return 0; }'

# weist <name> <erwarteter Text> <quelle> [Schalter...]
weist() {
  local name="$1" text="$2"; printf '%s\n' "$3" > "$TMP/f.lyx"; shift 3
  rm -f "$TMP/f.out"
  timeout 60 "$LYXC" "$TMP/f.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/f.out" "$@" > "$TMP/log" 2>&1; local rc=$?
  # #4066: 124 (Zeitueberschreitung) ist keine Abweisung.
  if [ $rc -eq 0 ] || [ $rc -ge 124 ]; then no "$name" "rc=$rc"; return; fi
  if [ -e "$TMP/f.out" ]; then no "$name" "Erzeugnis geschrieben"; return; fi
  grep -qF -- "$text" "$TMP/log" && ok "$name" || no "$name" "Meldung fehlt: $(grep -i error "$TMP/log" | head -3)"
}
# geht <name> <erwarteter rc> <quelle>
geht() {
  printf '%s\n' "$3" > "$TMP/g.lyx"
  "$LYXC" "$TMP/g.lyx" --std-path="$ROOT" -I "$TMP" -o "$TMP/g.out" > "$TMP/log" 2>&1 || { no "$1" "$(grep -i error "$TMP/log")"; return; }
  "$TMP/g.out"; local rc=$?
  [ $rc -eq "$2" ] && ok "$1" || no "$1" "rc=$rc statt $2"
}

ACC='@accuracy(abs: 0.000001, rel: 0.0)'
F='fn d(raw: int64): f64 { var x: num := raw as num; return (x / 10) as f64; }'
P='@numeric(mode: precision, bits: 53)'

# Ohne Profil NUM001, mit Profil NUM005 — nie angenommen.
weist "num ohne Profil"           "NUM001" "$F"$'\n'"$MAIN"
weist "@accuracy ohne Profil"     "NUM001" "$ACC"$'\n'"fn d(): int64 { return 1; }"$'\n'"$MAIN"
weist "precision"                 "Profil: precision bits=53 (Funktion, Zeile 2)" "$ACC"$'\n'"$P"$'\n'"$F"$'\n'"$MAIN"
weist "adaptive"                  "Profil: adaptive bits=24 max_bits=53" "@numeric(mode: adaptive, bits: 24, max_bits: 53)"$'\n'"$F"$'\n'"$MAIN"
weist "fixed, nach pub"           "Profil: fixed width=32 frac=19" "pub @numeric(mode: fixed, width: 32, frac: 19) $F"$'\n'"$MAIN"
weist "Unit-Direktive"            "Profil: precision bits=24 (Unit, Zeile 1)" "@numeric(mode: precision, bits: 24);"$'\n'"$F"$'\n'"$MAIN"
weist "Funktion vor Unit"         "Profil: precision bits=53 (Funktion" "@numeric(mode: precision, bits: 24);"$'\n'"$P"$'\n'"$F"$'\n'"$MAIN"
geht  "Direktive allein warnt nur"  0 "@numeric(mode: precision, bits: 24);"$'\n'"$MAIN"
grep -qF "erreicht keine Funktion" "$TMP/log" && ok "Warnung Direktive allein" || no "Warnung Direktive allein" "$(head -3 "$TMP/log")"
weist "@numeric ohne num"         "NUM005" "$P"$'\n'"fn d(): int64 { return 1; }"$'\n'"$MAIN"
weist "Methode mit num"           "NUM001" "type K = class { fn m() { var x: num := 1; } };"$'\n'"$MAIN"
weist "Cast as num"               "NUM001" "fn d(): int64 { var x: int64 := (1 as num) as int64; return x; }"$'\n'"$MAIN"

# Nur lokal.
weist "num als Parameter"         "nur lokal" "fn d(a: num) { }"$'\n'"$MAIN"
weist "num als Rueckgabe (pub)"   "nur lokal" "pub fn d(): num { return 1; }"$'\n'"$MAIN"
weist "num im Struct"             "nur lokal" "type S = struct { a: num; };"$'\n'"$MAIN"
weist "num global"                "nur lokal" "var g: num := 1;"$'\n'"$MAIN"

# Positionen.
POS="nur an einer freien Funktion"
weist "an struct"                 "$POS" "$ACC"$'\n'"type S = struct { a: int64; };"$'\n'"$MAIN"
weist "an var"                    "$POS" "$P var g: int64 := 1;"$'\n'"$MAIN"
weist "an Anweisung"              "$POS" "fn main(): int64 { $P var x: int64 := 1; return 0; }"
weist "an Methode"                "$POS" "type K = class { $P fn m() { } };"$'\n'"$MAIN"
weist "an geschachtelter fn"      "$POS" "fn main(): int64 { $P fn h(): int64 { return 1; } return 0; }"
weist "@accuracy als Direktive"   "nicht fuer die Unit" "$ACC;"$'\n'"$MAIN"
weist "Direktive nach fn"         "in den Kopf der Unit" "$MAIN"$'\n'"$P;"

# Schluessel und Parameter.
fn1() { printf '%s\nfn d(): int64 { return 1; }\n%s' "$1" "$MAIN"; }
weist "accuracy doppelt"          "Schluessel doppelt" "$(fn1 '@accuracy(abs: 1.0, abs: 1.0)')"
weist "accuracy unbekannt"        "unbekannter Schluessel" "$(fn1 '@accuracy(abz: 1.0)')"
weist "accuracy beide null"       "muss positiv" "$(fn1 '@accuracy(abs: 0.0, rel: 0)')"
weist "accuracy negativ"          "Dezimalkonstante" "$(fn1 '@accuracy(abs: -1.0)')"
weist "accuracy hex"              "Dezimalkonstante" "$(fn1 '@accuracy(abs: 0x10)')"
weist "accuracy unendlich"        "Dezimalkonstante" "$(fn1 '@accuracy(abs: 1.0e999)')"
weist "zweimal @accuracy"         "@accuracy doppelt" "$(fn1 "$ACC $ACC")"
weist "numeric doppelt"           "Schluessel doppelt" "$(fn1 '@numeric(mode: precision, bits: 53, bits: 53)')"
weist "numeric unbekannt"         "unbekannter Schluessel" "$(fn1 '@numeric(mode: precision, bit: 53)')"
weist "mode unbekannt"            "mode muss" "$(fn1 '@numeric(mode: exact)')"
weist "bits passt nicht"          "unpassende" "$(fn1 '@numeric(mode: precision, bits: 32)')"
weist "frac bei precision"        "unpassende" "$(fn1 '@numeric(mode: precision, bits: 53, frac: 1)')"
weist "max_bits fehlt"            "unpassende" "$(fn1 '@numeric(mode: adaptive, bits: 24)')"
weist "width fehlt"               "unpassende" "$(fn1 '@numeric(mode: fixed, frac: 19)')"
weist "zwei Profile an fn"        "NUM001: zweites" "$(fn1 "$P $P")"
weist "zwei Unit-Direktiven"      "NUM001: zweite" "$P;"$'\n'"$P;"$'\n'"$MAIN"

# Jeder Ausgang: Objekt, andere Ziele, Unit-Uebersetzung, Lint, Import.
Q="$ACC"$'\n'"$P"$'\n'"$F"$'\n'"$MAIN"
weist "--emit=obj"                "NUM005" "$Q" --emit=obj
weist "--target=arm64"            "NUM005" "$Q" --target=arm64
weist "--target=riscv"            "NUM005" "$Q" --target=riscv
weist "--lint-only"               "NUM005" "$Q" --lint-only
weist "--compile-unit"            "NUM005" "unit f;"$'\n'"pub $ACC $P $F" --compile-unit
printf 'unit nu;\n%s\n%s\npub %s\n' "$ACC" "$P" "${F/fn d/fn d}" > "$TMP/nu.lyx"
weist "importierte Unit"          "NUM005" "import nu;"$'\n'"$MAIN"

# #3814: ein IMPORTIERTER Typ `num` meint diesen; ohne ihn bleibt NUM001 (auch in einer Unit).
printf 'unit nty;\npub type num = struct { v: int64; };\n' > "$TMP/nty.lyx"
geht "importierter Typ num" 7 'import nty;
fn f(a: num): int64 { return a.v; }
fn main(): int64 { var n: num; n.v := 7; return f(n); }'
weist "Import ohne Typ num: lokal" "NUM001" 'import std.io;
fn main(): int64 { var n: num; return 0; }'
weist "Import ohne Typ num: Signatur" "NUM005" 'import std.io;
fn f(a: num): int64 { return 0; }
fn main(): int64 { return 0; }'
printf 'unit nb;\nimport std.io;\npub fn g(): int64 { var n: num; return 1; }\n' > "$TMP/nb.lyx"
weist "num in importierter Unit ohne Typ" "NUM001" 'import nb;
fn main(): int64 { return g(); }'

# Altcode: num und fixed bleiben Namen.
geht "num/fixed als Namen" 12 'type S = struct { num: int64; fixed: int64; };
fn numeric(accuracy: int64): int64 { return accuracy; }
fn main(): int64 { var num: int64 := 5; var fixed: int64 := 7; var s: S; s.num := num; s.fixed := numeric(fixed); return s.num + s.fixed; }'
geht "eigener Typ num" 3 'type num = int64;
fn f(a: num): num { return a; }
var g: num := 2;
fn main(): int64 { var x: num := 1; return f(x) + g; }'

# #4066: weitere Anweisungsformen endeten ebenso nicht.
weist "an return"                 "$POS" "fn main(): int64 { $P return 0; }"
weist "vor Blockende"             "$POS" "fn main(): int64 { var x: int64 := 0; $P }"
# #4067: nach der Unit-Direktive folgt ein Ebene-Konstrukt.
U='@numeric(mode: precision, bits: 24);'
weist "Unit-Direktive vor @if"    "Profil: precision bits=24 (Unit, Zeile 1)" "$U"$'\n''@if (TARGET_WINDOWS == 1) { }'$'\n'"$F"$'\n'"$MAIN"
# Die Direktive selbst bleibt abgewiesen (NUM005, kein Rechenweg) -- aber erst
# nach dem Parsen; vorher endete es an Zeile 2 mit "unexpected top-level token".
weist "Unit-Direktive, @if/@else mit fn" "NUM005" "$U"$'\n''@if (TARGET_WINDOWS == 1) { fn w(): int64 { return 1; } } @else { fn w(): int64 { return 7; } }'$'\n''fn main(): int64 { return w(); }'
weist "Unit-Direktive vor @io_check" "NUM005" "$U"$'\n''@io_check(false);'$'\n''fn main(): int64 { return 3; }'

echo "== $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
