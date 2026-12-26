#!/usr/bin/env bash
# tests/ifc_abnahme_3716_test.sh -- Abnahme Stufe 1 (explicit-v1): §15.1,
# metamorphe Tests, Fuzzing, mit und ohne Optimierung, bytegleich, Demo (#3716).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
. "$(dirname "$0")/lib/ifc_sonden.sh"
N='@no_log
type Status = pchar;
@local_only
type Akte = pchar;'
# §15.1, Zeilen der Stufe 1 (spec §13).
leck z1_direkt   "$(m 'PrintLn(p);')"
leck z2_netz     'import std.net.http;
@local_only
type Lokal = pchar;
fn main(): int64 { var p: Lokal := "g"c; var n: pchar := StrConcat("pw="c, p); HTTPPost("h"c, "/"c, n as int64, 1); return 0; }' 002
leck z3_cast     "$(m 'var a: int64 := p as int64; PrintLn(a as pchar);')"
leck z4_kodiert  "$(m 'var h: int64 := 0; var i: int64 := 0; while (i < StrLen(p)) { h := h * 31 + StrCharAt(p, i); i := i + 1; } PrintInt(h);')"
rein z5_oeffentlich "$(m 'PrintLn("fertig"c);')"
rein z6_vergleich   "$(m 'var ok: bool := StrEquals(p, "x"c); var n: int64 := 1;')"
offen z9_ffi     '@cap(system.exit)
extern fn puts(s: pchar): int64 link "libc.so.6";
fn main(): int64 { var p: Geheim := "g"c; puts(p); return 0; }'

# Metamorph: Zwischenvariablen und gleichwertige Formen verbergen nichts,
# und aus oeffentlichen Daten wird kein Befund.
FORMEN=('StrConcat("a"c, @)' 'StrCopy(@)' '("a"c + @)' '((@) as int64 as pchar)' 'durch(@)' 'aus_feld(@)' 'aus_array(@)' 'rek(@, 3)')
HILFEN='type H = struct { s: pchar; };
fn durch(s: pchar): pchar { return s; }
fn aus_feld(s: pchar): pchar { var h: H; h.s := s; return h.s; }
fn aus_array(s: pchar): pchar { var a: int64[2]; a[0] := s as int64; return a[0] as pchar; }
fn rek(s: pchar, n: int64): pchar { if (n > 0) { return rek(s, n - 1); } return s; }'
# Fester Startwert: jeder Lauf erzeugt dieselben 20 Programme.
RANDOM=3716
fehler=0
for lauf in $(seq 1 20); do
  e='@'; v=0; rumpf=''
  for stufe in $(seq 1 $((RANDOM % 6 + 1))); do
    f="${FORMEN[$((RANDOM % ${#FORMEN[@]}))]}"; e="${f//@/$e}"
    if [ $((RANDOM % 2)) = 0 ]; then v=$((v+1)); rumpf="$rumpf var v$v: pchar := ${e//@/QUELLE};"; e="v$v"; rumpf="${rumpf//QUELLE/@}"; fi
  done
  alles="$rumpf PrintLn($e);"
  for seite in geheim offen; do
    if [ $seite = geheim ]; then q=p; else q='"x"c'; fi
    bau "$HILFEN
fn main(): int64 { var p: Geheim := \"g\"c; ${alles//@/$q} return 0; }"
    if [ $seite = geheim ]; then grep -q '^LYX-FLOW-001' "$TMP/p.log" || { fehler=1; echo "  Fuzz $lauf uebersieht: $alles $(zeig)"; }
    elif [ $RC != 0 ] || grep -q '^LYX-FLOW' "$TMP/p.log"; then fehler=1; echo "  Fuzz $lauf Fehlalarm: $alles $(zeig)"; fi
  done
done
if [ $fehler = 0 ]; then ok "fuzz 20 Ketten beidseitig"; else nok fuzz; fi

# Mit und ohne Optimierung dieselbe Entscheidung.
printf '%s\n%s\n' "$T" "$(m 'var a: pchar := p; if (false) { PrintLn(a); } var b: int64 := z * 0; PrintInt(b);')" > "$TMP/o.lyx"
a="$(timeout 120 "$LYXC" "$TMP/o.lyx" --std-path="$ROOT" --flow=explicit -o "$TMP/o1" 2>&1 | grep -c '^LYX-FLOW')"
b="$(timeout 120 "$LYXC" "$TMP/o.lyx" --std-path="$ROOT" --flow=explicit --no-opt -o "$TMP/o2" 2>&1 | grep -c '^LYX-FLOW')"
if [ "$a" = "$b" ] && [ "$a" -ge 1 ]; then ok "optimiert gleich ($a Befunde)"; else nok "optimiert $a gegen $b"; fi

# Das Erzeugnis haengt nicht am Schalter: Laufzeit ohne Aufschlag.
printf '%s\n%s\n' "$T" "$(m 'PrintLn("x"c);')" > "$TMP/g.lyx"
timeout 120 "$LYXC" "$TMP/g.lyx" --std-path="$ROOT" -o "$TMP/g1" > /dev/null 2>&1
timeout 120 "$LYXC" "$TMP/g.lyx" --std-path="$ROOT" --flow=explicit -o "$TMP/g2" > /dev/null 2>&1
if [ -s "$TMP/g1" ] && cmp -s "$TMP/g1" "$TMP/g2"; then ok bytegleich; else nok bytegleich; fi

# Demo §18, Compilerteil, synthetische Daten: erst abgewiesen, dann korrigiert.
demo() { printf 'import std.net.http;
@confidential
type Passwort = pchar;
fn pruefe(p: Passwort): bool { return StrEquals(p, "test-geheim"c); }
fn audit(status: pchar) { PrintLn(status); }
fn melde(text: pchar) { HTTPPost("audit.invalid"c, "/"c, text as int64, StrLen(text)); }
fn main(): int64 {
  var p: Passwort := "test-geheim"c;
  if (pruefe(p)) { audit("angemeldet"c); }
  melde(%s);
  return 0;
}\n' "$1" > "$TMP/demo.lyx"
  timeout 120 "$LYXC" "$TMP/demo.lyx" --std-path="$ROOT" --flow=explicit -o "$TMP/demo" > "$TMP/p.log" 2>&1; RC=$?; }
demo 'p'
if [ $RC != 0 ] && grep -q '^LYX-FLOW-001' "$TMP/p.log" && grep -q 'melde (Zeile' "$TMP/p.log" && ! grep -q 'test-geheim' "$TMP/p.log"; then ok demo_abgewiesen; else nok "demo_abgewiesen: $(zeig)"; fi
demo '"angemeldet"c'
if [ $RC = 0 ] && ! grep -q '^LYX-FLOW' "$TMP/p.log"; then ok demo_korrigiert; else nok "demo_korrigiert: $(zeig)"; fi
exit $FAIL
