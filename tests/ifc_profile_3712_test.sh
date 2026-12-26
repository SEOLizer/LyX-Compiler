#!/usr/bin/env bash
# tests/ifc_profile_3712_test.sh -- Profile off/report/explicit, Diagnosen
# LYX-FLOW-001/002/003, Zeilen aus docs/ifc-spezifikation.md 13 (#3712).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: rc $RC $(grep -m6 -e LYX -e IFC -e rror "$TMP/p.log")"; FAIL=1; }
src() { printf '%s\n' "$1" > "$TMP/p.lyx"; }
bau() { rm -f "$TMP/p"; timeout 120 "$LYXC" "$TMP/p.lyx" --std-path="$ROOT" -o "$TMP/p" "$@" > "$TMP/p.log" 2>&1; RC=$?; }
T='@confidential
type Password = pchar;
@local_only
type Lokal = pchar;
@no_log
type Intern = pchar;'
# fall NAME CODE QUELLE: explicit scheitert mit genau diesem Code, kein Erzeugnis.
fall() { src "$T
$3"; bau --flow=explicit
  if [ $RC != 0 ] && [ ! -e "$TMP/p" ] && grep -q "^$2 $TMP/p.lyx:[0-9]*:[0-9]*:[0-9]*: " "$TMP/p.log" \
     && [ "$(grep -c '^LYX-FLOW-00[123]' "$TMP/p.log")" = 1 ]; then ok "$1"; else nok "$1"; fi; }
ganz() { src "$T
$2"; bau --flow=explicit
  if [ $RC = 0 ] && [ -x "$TMP/p" ] && ! grep -q '^LYX-FLOW' "$TMP/p.log" && grep -q '^IFC-Profil explicit: 0 Verstoesse, 0 ungeprueft' "$TMP/p.log"; then ok "$1"; else nok "$1"; fi; }
m() { printf 'fn main(): int64 { %s return 0; }' "$1"; }
NETZ='var fd: int64 := sys_socket(2, 2, 0);'

fall print_direkt  LYX-FLOW-001 "$(m 'var p: Password := "g"c; PrintLn(p);')"
fall netz_konkat   LYX-FLOW-002 "$(m "var p: Lokal := \"g\"c; $NETZ var m: pchar := StrConcat(\"pw: \"c, p); sys_send(fd, m, 2, 0);")"
fall netz_geheim   LYX-FLOW-001 "$(m "var p: Password := \"g\"c; $NETZ sys_send(fd, p, 2, 0);")"
fall cast_vorher   LYX-FLOW-001 "$(m 'var p: Password := "g"c; var s: pchar := p as pchar; PrintLn(s);')"
fall hash_log      LYX-FLOW-001 "$(m 'var p: Password := "g"c; var h: int64 := crc32c(0, p as int64); PrintInt(h);')"
fall kodiert_log   LYX-FLOW-003 "$(m 'var p: Intern := "g"c; var h: pchar := IntToStr(StrLen(p)); PrintLn(h);')"
fall datei_nolog   LYX-FLOW-003 "$(m 'var p: Intern := "g"c; FileWriteAll("f"c, p, 1);')"
ganz oeffentlich   "$(m 'PrintLn("hallo"c); var s: pchar := "x"c; PrintLn(s);')"
ganz lokal_erlaubt "$(m 'var p: Lokal := "g"c; PrintLn(p); var q: Intern := "g"c; var fd: int64 := sys_socket(2, 2, 0); sys_send(fd, q, 1, 0);')"
ganz vergleich     "$(m 'var p: Password := "g"c; var ok: bool := StrEquals(p, "x"c); if (ok) { }')"
# das Ergebnis des Vergleichs traegt die Kennzeichnung weiter
fall vergleich_aus LYX-FLOW-001 "$(m 'var p: Password := "g"c; var ok: bool := StrEquals(p, "x"c); PrintInt(ok as int64);')"
# Vorrang 002 > 003 > 001
fall vorrang       LYX-FLOW-002 "@confidential
@no_log
@local_only
type Alles = pchar;
$(m 'var p: Alles := "g"c; var fd: int64 := sys_socket(2, 2, 0); sys_send(fd, p, 1, 0);')"

L="$T
$(m 'var p: Password := "g"c; PrintLn(p);')"
src "$L"
bau; A=$RC; cp "$TMP/p" "$TMP/ohne" 2>/dev/null
if [ $A = 0 ] && ! grep -q 'LYX-FLOW\|^IFC' "$TMP/p.log"; then ok ohne_flow; else nok ohne_flow; fi
bau --flow=off
if [ $RC = 0 ] && cmp -s "$TMP/p" "$TMP/ohne" && ! grep -q 'LYX-FLOW\|^IFC' "$TMP/p.log"; then ok flow_off; else nok flow_off; fi
bau --flow=report
if [ $RC = 0 ] && cmp -s "$TMP/p" "$TMP/ohne" && grep -q '^LYX-FLOW-001' "$TMP/p.log" && grep -q '^IFC-Bericht (Profil report, kein Nachweis): 1 Verstoesse' "$TMP/p.log"; then ok flow_report; else nok flow_report; fi
schalter() { bau "${@:3}"; if [ $RC != 0 ] && [ ! -e "$TMP/p" ] && grep -q "$2" "$TMP/p.log"; then ok "$1"; else nok "$1"; fi; }
schalter unbekannt    LYX-IFC-005 --flow=voll
schalter ohne_wert    LYX-IFC-005 --flow
schalter strict       LYX-IFC-005 --flow=strict
schalter herab        LYX-IFC-006 --flow=explicit --flow=off
schalter herab_davor  LYX-IFC-006 --flow=report --flow=explicit
schalter ziel         LYX-IFC-008 --flow=explicit --target=arm64
schalter lint         LYX-IFC-009 --flow=explicit --lint-only
bau --flow=explicit --flow=explicit
if [ $RC != 0 ] && grep -q '^LYX-FLOW-001' "$TMP/p.log"; then ok zweimal_gleich; else nok zweimal_gleich; fi

src "$(m 'PrintLn("x"c);')"; bau --flow=explicit
if [ $RC = 0 ] && grep -q '^IFC: keine Kennzeichnungen' "$TMP/p.log"; then ok ohne_kennzeichnung; else nok ohne_kennzeichnung; fi

# Belegbericht: Verpflichtung `flow`, PASS nur ohne Befund und ohne Ungeprueftes.
bericht() { src "$T
$2"; bau --flow="$1" --evidence-report "$TMP/e.json"
  python3 -I -c 'import json,sys
o=[x for x in json.load(open(sys.argv[1]))["obligations"] if x["kind"]=="flow"]
print(o[0]["status"] if o else "-")' "$TMP/e.json" 2>/dev/null; }
S="$(bericht explicit "$(m 'var p: Password := "g"c; var ok: bool := StrEquals(p, "x"c);')")"
if [ "$S" = PASS ]; then ok bericht_pass; else nok "bericht_pass $S"; fi
S="$(bericht explicit "fn f(s: pchar) { }
$(m 'var p: Password := "g"c; f(p);')")"
if [ "$S" = UNPROVEN ]; then ok bericht_offen; else nok "bericht_offen $S"; fi
S="$(bericht report "$(m 'var p: Password := "g"c; PrintLn(p);')")"
if [ "$S" = FAIL ]; then ok bericht_fail; else nok "bericht_fail $S"; fi
S="$(bericht report "$(m 'var p: Password := "g"c;')")"
if [ "$S" = UNPROVEN ]; then ok bericht_report; else nok "bericht_report $S"; fi

# Importierte Quelltext-Unit: Befund in der Unit, mit ihrem Pfad.
printf '%s\n' 'unit helfer;' '@confidential' 'pub type Token = pchar;' 'pub fn zeig(t: Token) { PrintLn(t); }' > "$TMP/helfer.lyx"
src "import helfer;
$(m 'var t: Token := "g"c; zeig(t);')"; bau -I "$TMP" --flow=explicit
if [ $RC != 0 ] && grep -q '^LYX-FLOW-001 .*helfer.lyx:4:' "$TMP/p.log"; then ok unit; else nok unit; fi
exit $FAIL
