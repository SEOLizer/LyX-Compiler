#!/usr/bin/env bash
# tests/linter_freigabe_3628_test.sh -- #3628: W038/W039 nennen die Funktion, die die
# Freigabe ausloest; die Zwischenspeicher-Probe fuer lnt_exprCls (Mutant 7).
#
# Wirkung am Text der Meldung, nicht nur "W038 vorhanden": die Gegenprobe mit direktem
# free() behaelt den alten Text. Vor dem Fix: die Aufruf-Faelle melden ohne Funktionsnamen.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cat > "$T/f.lyx" <<'L'
import src.std.alloc;

fn Weg(p: int64) { free(p, 8); }

fn Direkt() {
  var a: int64 := alloc(8);
  free(a, 8);
  free(a, 8);
}

fn ViaAufruf() {
  var b: int64 := alloc(8);
  Weg(b);
  free(b, 8);
}

fn NachAufruf() {
  var c: int64 := alloc(8);
  free(c, 8);
  Weg(c);
}

fn Lesen() {
  var d: int64 := alloc(8);
  Weg(d);
  var z: int64 := peek64(d);
}

fn main(): int64 { return 0; }
L
out="$("$LYXC" --std-path="$ROOT" --lint-only --warn-all "$T/f.lyx" 2>&1)"
has() { if printf '%s\n' "$out" | grep -qF -- "$1"; then ok "$2"; else no "$2" "$(printf '%s\n' "$out" | grep -E 'W03[89]')"; fi; }
has "W038 double free of 'a'"                       "Direkt: Gegenprobe ohne Funktion bleibt"
has "W038 double free of 'b'"                       "ViaAufruf: zweite Freigabe ist free()"
has "W038 double free of 'c' (via call of 'Weg')"   "NachAufruf: W038 nennt 'Weg'"
has "W039 use after free of 'd' (freed by call of 'Weg')" "Lesen: W039 nennt 'Weg' als Freigeber"

# Mutant 7 (lnt_exprCls, Zwischenspeicher-Pruefung): der erste Aufruf je Knoten muss
# rechnen, sonst gilt (1.5 * 2.0) als Klasse unbekannt und W013 schweigt.
printf 'fn main(): int64 {\n  var x: int64 := (1.5 * 2.0) as int64;\n  return x;\n}\n' > "$T/w13.lyx"
if "$LYXC" --std-path="$ROOT" --lint-only --warn-all "$T/w13.lyx" 2>&1 | grep -q "W013 float to int cast"; then ok "W013: Gleitkomma-Rechnung ueber den Zwischenspeicher erkannt"
else no "W013: Gleitkomma-Rechnung" "W013 fehlt"; fi

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
