#!/usr/bin/env bash
# tests/linter_konfiguration_3403_test.sh — #3403: Linter-Konfiguration je Code
# und Unterdrueckung an der Stelle.
#
#  * -W/-A/-D<code|gruppe> und --lint-warn=/--lint-allow=/--lint-deny= (Gruppen
#    defekt, stil; -Wall = --warn-all). Gemessen wird die WIRKUNG: welche Zeilen
#    kommen, der Exit-Code, und ob bei deny das Erzeugnis fehlt.
#  * @allow(Wnnn, ..) vor Funktion, Methode, verschachtelter Funktion, Anweisung:
#    nur die Zielstelle schweigt, die Nachbarfunktion NICHT, und ein anderer Code
#    an derselben Stelle auch nicht. Das Erzeugnis ist mit und ohne @allow
#    bitgleich (das Attribut erreicht den Baum nicht).
#  * `_`-Praefix: lokale Variable schweigt zu W001 und W032, nicht zu W008/W009.
#
# BEIDE SEITEN: zu jeder Unterdrueckung der Gegenfall, der weiter melden muss.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
T="${TMPDIR:-/tmp}/lnk3403.$$"; mkdir -p "$T"; trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

# lint <datei> [Schalter...] -> "zeile:code" je Meldung, sortiert, in $got; rc in $rc
lint() { local f="$1"; shift; out="$( ( ulimit -v 8000000; "$LYXC" "$f" --lint-only --std-path="$ROOT" "$@" 2>&1 >/dev/null ) )"; rc=$?
  got="$(printf '%s\n' "$out" | grep -E '^[^ ]+:[0-9]+: W[0-9]{3} ' | sed -E 's#^[^:]+:([0-9]+): (W[0-9]{3}).*#\1:\2#' | sort -n | tr '\n' ' ')"; }
check() { # name erwartet
  if [ "$got" = "$2 " ] || { [ -z "$2" ] && [ -z "$got" ]; }; then ok "$1"; else no "$1" "erwartet [$2] bekommen [$got]"; fi; }

# Grundquelle: zwei gleichgebaute Funktionen A und B, je ein leerer Block (W007,
# Zeile 3 bzw. 8), ein ungelesenes Lokal (W001) und eine Beschattung (W008).
cat > base.lyx <<'EOF'
fn A(c: int64): int64 {
  var u: int64 := 1;
  if (c > 0) { }
  var c2: int64 := c;
  if (c2 > 1) { var c2: int64 := 2; return c2; }
  return c2;
}
fn B(c: int64): int64 {
  var u: int64 := 1;
  if (c > 0) { }
  var c2: int64 := c;
  if (c2 > 1) { var c2: int64 := 2; return c2; }
  return c2;
}
fn main(): int64 { return A(1) + B(1); }
EOF
lint base.lyx; check "Grundlage: A und B melden W001/W007/W008" "2:W001 3:W007 5:W008 9:W001 10:W007 12:W008"

# ---- Schalter je Code ------------------------------------------------------
lint base.lyx -AW007;            check "-AW007 schweigt W007 in beiden, W001/W008 bleiben" "2:W001 5:W008 9:W001 12:W008"
lint base.lyx -A007;             check "-A007 (ohne W) wie -AW007" "2:W001 5:W008 9:W001 12:W008"
lint base.lyx -A7;               check "-A7 wie -AW007" "2:W001 5:W008 9:W001 12:W008"
lint base.lyx --lint-allow=W007,W001; check "--lint-allow=W007,W001" "5:W008 12:W008"
lint base.lyx -Adefekt;          check "-Adefekt schweigt alle Defektcodes" ""
lint base.lyx -AW007 -AW001 -AW008; check "drei -A hintereinander" ""
# Stil: ohne --warn-all stumm, mit -W<code> genau dieser Code, mit -Wstil/-Wall alle
cat > stil.lyx <<'EOF'
fn Bad(c: int64): int64 {
  var r: int64 := 5;
  return r + c;
}
fn main(): int64 { return Bad(1); }
EOF
lint stil.lyx;                   check "Stil schweigt ohne Schalter (W004 Bad? PascalCase ok; W009 r)" ""
lint stil.lyx -WW009;            check "-WW009 schaltet genau W009 ein" "2:W009"
lint stil.lyx -W9;               check "-W9 wie -WW009" "2:W009"
lint stil.lyx -Wstil;            check "-Wstil schaltet die Stilgruppe ein" "2:W009"
lint stil.lyx -Wall;             check "-Wall = --warn-all (stand in --help, war unbekannter Schalter)" "2:W009"
lint stil.lyx --warn-all -Astil; check "-Astil schlaegt --warn-all" ""
lint stil.lyx --warn-all -AW009; check "-AW009 schlaegt --warn-all" ""
lint stil.lyx --lint-warn=W009;  check "--lint-warn=W009" "2:W009"
lint stil.lyx --lint-warn=stil;  check "--lint-warn=stil" "2:W009"
lint stil.lyx -W9 -A9;           check "spaetere Angabe gewinnt (-W9 -A9)" ""
lint stil.lyx -A9 -W9;           check "spaetere Angabe gewinnt (-A9 -W9)" "2:W009"
lint stil.lyx -Astil -W9;        check "Einzelcode schlaegt Gruppe, Reihenfolge egal (-Astil -W9)" "2:W009"
lint stil.lyx -W9 -Astil;        check "Einzelcode schlaegt Gruppe, Reihenfolge egal (-W9 -Astil)" "2:W009"
# -W und -D schalten den Linter ein (ohne --lint), -A nicht
out="$( ( ulimit -v 8000000; "$LYXC" stil.lyx -o stil.out --std-path="$ROOT" -WW009 2>&1 ) )"
case "$out" in *"W009"*) ok "-W ohne --lint schaltet den Linter ein";; *) no "-W ohne --lint" "keine Meldung: $out";; esac
out="$( ( ulimit -v 8000000; "$LYXC" base.lyx -o base.out --std-path="$ROOT" -AW007 2>&1 ) )"
case "$out" in *"W0"*) no "-A allein schaltet den Linter ein" "$out";; *) ok "-A allein schaltet den Linter NICHT ein";; esac

# ---- Abweisung unbekannter Namen (laut, Exit 2, kein Erzeugnis) ---------------
for bad in -AW999 -AW000 -Afoo -DW041 "--lint-deny=W007,xyz" "--lint-allow=" "-W" "-AW07x"; do
  rm -f bad.out
  ( ulimit -v 8000000; "$LYXC" base.lyx -o bad.out --std-path="$ROOT" $bad >bad.log 2>&1 ); r=$?
  if [ $r -ne 0 ] && [ ! -e bad.out ] && grep -q "Lint-Code\|Schalter" bad.log; then ok "weist $bad ab (rc=$r, kein Erzeugnis)"; else no "weist $bad ab" "rc=$r $(head -c 200 bad.log | tr '\n' ' ')"; fi
done

# ---- deny: Exit-Code und Erzeugnis ---------------------------------------------
rm -f d.out; ( ulimit -v 8000000; "$LYXC" base.lyx -o d.out --std-path="$ROOT" -DW007 >d.log 2>&1 ); r=$?
if [ $r -eq 1 ] && [ ! -e d.out ] && grep -q "W007" d.log && grep -q "abgebrochen" d.log; then ok "-DW007: Exit 1, kein Erzeugnis, Meldung"; else no "-DW007" "rc=$r Erzeugnis=$([ -e d.out ] && echo ja || echo nein) $(head -c 300 d.log | tr '\n' ' ')"; fi
rm -f d.out; ( ulimit -v 8000000; "$LYXC" base.lyx -o d.out --std-path="$ROOT" -DW006 >d.log 2>&1 ); r=$?
if [ $r -eq 0 ] && [ -e d.out ]; then ok "-DW006 (Code kommt nicht vor): Exit 0, Erzeugnis da"; else no "-DW006" "rc=$r"; fi
rm -f d.out; ( ulimit -v 8000000; "$LYXC" base.lyx -o d.out --std-path="$ROOT" -DW007 -AW007 >d.log 2>&1 ); r=$?
if [ $r -eq 0 ] && [ -e d.out ]; then ok "-DW007 -AW007: spaeteres allow gewinnt, Erzeugnis da"; else no "-DW007 -AW007" "rc=$r"; fi
rm -f d.out; ( ulimit -v 8000000; "$LYXC" base.lyx -o d.out --std-path="$ROOT" -Ddefekt -AW007 -AW001 -AW008 >d.log 2>&1 ); r=$?
if [ $r -eq 0 ] && [ -e d.out ]; then ok "-Ddefekt, drei Einzelcodes erlaubt: alles geschwiegen, Erzeugnis da"; else no "-Ddefekt -AW.." "rc=$r"; fi
rm -f d.out; ( ulimit -v 8000000; "$LYXC" base.lyx -o d.out --std-path="$ROOT" -Ddefekt -AW007 >d.log 2>&1 ); r=$?
if [ $r -eq 1 ] && [ ! -e d.out ] && ! grep -q "W007" d.log && grep -q "W001" d.log; then ok "-Ddefekt -AW007: Rest der Gruppe bricht ab, W007 nicht"; else no "-Ddefekt -AW007" "rc=$r $(head -c 300 d.log | tr '\n' ' ')"; fi
rm -f d.out; ( ulimit -v 8000000; "$LYXC" stil.lyx -o d.out --std-path="$ROOT" -DW009 >d.log 2>&1 ); r=$?
if [ $r -eq 1 ] && [ ! -e d.out ] && grep -q "W009" d.log; then ok "-DW009 (Stilcode) meldet ohne --warn-all und bricht ab"; else no "-DW009" "rc=$r"; fi
rm -f d.out; ( ulimit -v 8000000; "$LYXC" stil.lyx -o d.out --std-path="$ROOT" --lint-deny=W009 >d.log 2>&1 ); r=$?
if [ $r -eq 1 ] && [ ! -e d.out ]; then ok "--lint-deny=W009: Exit 1, kein Erzeugnis"; else no "--lint-deny=W009" "rc=$r"; fi
rm -f d.out; ( ulimit -v 8000000; "$LYXC" base.lyx -o d.out --std-path="$ROOT" --lint --warnings-as-errors -AW007 -AW001 -AW008 >d.log 2>&1 ); r=$?
if [ $r -eq 0 ] && [ -e d.out ]; then ok "--warnings-as-errors zaehlt unterdrueckte Codes nicht (#2947)"; else no "-we + -A" "rc=$r $(head -c 200 d.log | tr '\n' ' ')"; fi
rm -f d.out; ( ulimit -v 8000000; "$LYXC" base.lyx -o d.out --std-path="$ROOT" --lint --warnings-as-errors -AW007 >d.log 2>&1 ); r=$?
if [ $r -eq 1 ] && [ ! -e d.out ]; then ok "--warnings-as-errors mit Rest-Warnungen bricht ab"; else no "-we Rest" "rc=$r"; fi

# ---- @allow ---------------------------------------------------------------------
# an der Funktion: nur A schweigt; die Meldung eines ANDEREN Codes in A bleibt
sed '1s/^/@allow(W007) /' base.lyx > a1.lyx
lint a1.lyx;  check "@allow(W007) vor A: nur A schweigt W007, B nicht, W001/W008 in A bleiben" "2:W001 5:W008 9:W001 10:W007 12:W008"
sed '1s/^/@allow(W007, W001, W008) /' base.lyx > a2.lyx
lint a2.lyx;  check "@allow(W007, W001, W008) vor A: A ganz still, B meldet" "9:W001 10:W007 12:W008"
sed '1s/^/@allow(defekt) /' base.lyx > a3.lyx
lint a3.lyx;  check "@allow(defekt) vor A" "9:W001 10:W007 12:W008"
sed '8s/^/@allow(W007)\n/' base.lyx > a4.lyx
lint a4.lyx;  check "@allow(W007) auf eigener Zeile vor B (Zeilen verschieben sich um 1)" "2:W001 3:W007 5:W008 10:W001 13:W008"
# Attribut zwischen anderen Attributen: @export @allow(..) fn / @allow(..) @export fn
sed '1s/^/@export @allow(W007) /' base.lyx > a5.lyx
lint a5.lyx;  check "@export @allow(W007) fn A" "2:W001 5:W008 9:W001 10:W007 12:W008"
sed '1s/^/@allow(W007) @export /' base.lyx > a6.lyx
lint a6.lyx;  check "@allow(W007) @export fn A" "2:W001 5:W008 9:W001 10:W007 12:W008"
# Gruppe stil per @allow: nur mit --warn-all sichtbar, dort unterdrueckt
cat > gs.lyx <<'EOF'
@allow(stil) fn Gs(c: int64): int64 {
  var r: int64 := c;
  if (c > 0) { }
  return r;
}
fn Gt(c: int64): int64 {
  var r: int64 := c;
  if (c > 0) { }
  return r;
}
fn main(): int64 { return Gs(1) + Gt(1); }
EOF
lint gs.lyx --warn-all; check "@allow(stil): W009 in Gs schweigt, W007 (defekt) bleibt, Gt meldet beides" "3:W007 7:W009 8:W007"
# Anweisung: nur diese
cat > st.lyx <<'EOF'
fn S(c: int64): int64 {
  @allow(W007) if (c > 0) { }
  if (c > 1) { }
  @allow(W007) while (c > 5) { }
  if (c > 2) { } else { c := 3; }
  return c;
}
fn main(): int64 { return S(1); }
EOF
lint st.lyx;  check "@allow(W007) vor Anweisung: nur diese Zeile schweigt (Zeile 3 und 5 bleiben)" "3:W007 5:W007"
# Methode und verschachtelte Funktion
cat > me.lyx <<'EOF'
pub type K = class {
  f: int64;
  @allow(W007) pub fn M(c: int64): int64 {
    if (c > 0) { }
    return c;
  }
  pub fn N(c: int64): int64 {
    if (c > 0) { }
    return c;
  }
};
fn Aussen(c: int64): int64 {
  @allow(W007) fn Innen(d: int64): int64 {
    if (d > 0) { }
    return d;
  }
  if (c > 0) { }
  return Innen(c);
}
fn main(): int64 { return Aussen(1); }
EOF
lint me.lyx;  check "@allow vor Methode und vor verschachtelter Funktion" "8:W007 17:W007"
# Fehlerfaelle: unbekannter Code, fehlendes Komma -> Parse-Fehler, kein Erzeugnis
for bad in "@allow(W999)" "@allow(W007 W008)" "@allow(W007,)" "@allow(W007"; do
  printf '%s fn A(): int64 { return 1; }\nfn main(): int64 { return A(); }\n' "$bad" > bad.lyx
  rm -f bad.out; ( ulimit -v 8000000; "$LYXC" bad.lyx -o bad.out --std-path="$ROOT" >bad.log 2>&1 ); r=$?
  if [ $r -ne 0 ] && [ ! -e bad.out ] && grep -q "allow" bad.log; then ok "weist '$bad' ab (rc=$r)"; else no "weist '$bad' ab" "rc=$r $(head -c 200 bad.log | tr '\n' ' ')"; fi
done
# @allow darf kein Erzeugnis veraendern
sed '1s/^/@allow(W007) /' base.lyx > e1.lyx
( "$LYXC" base.lyx -o e0.out --std-path="$ROOT" >/dev/null 2>&1 ); ( "$LYXC" e1.lyx -o e1.out --std-path="$ROOT" >/dev/null 2>&1 )
if [ -e e0.out ] && [ -e e1.out ] && cmp -s e0.out e1.out; then ok "Erzeugnis mit und ohne @allow ist bitgleich"; else no "bitgleich" "unterschiedlich oder fehlt"; fi

# ---- _-Praefix an lokalen Variablen (gemessen, #3403 Punkt 3) -------------------
cat > un.lyx <<'EOF'
fn F(_a: int64, b: int64): int64 {
  var _x: int64 := 1;
  var _y: int64 := 2;
  var _z: int64 := 3;
  _z := 4;
  var x: int64 := 1;
  var w: int64 := 1;
  if (b > 0) { var _x: int64 := 5; _x := 6; }
  return _y + b + w + x;
}
fn main(): int64 { return F(1, 2); }
EOF
lint un.lyx --warn-all
# W001/W002/W003/W032 schweigen fuer _-Namen; W008 (Beschattung) und W009 (nie geaendert) nicht
check "_-Praefix: W001/W002/W032 still; W008 Zeile 8, W009 fuer _y (3) und x, w bleiben" "3:W009 6:W009 7:W009 8:W008"

echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
