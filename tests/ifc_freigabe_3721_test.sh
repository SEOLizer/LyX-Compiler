#!/usr/bin/env bash
# tests/ifc_freigabe_3721_test.sh -- Herabstufung nur ueber @declassify mit
# einer Policy aus --flow-trust; sonst LYX-FLOW-007 (#3721).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: rc $RC $(grep -m6 -e LYX -e IFC -e rror "$TMP/p.log")"; FAIL=1; }
src() { printf '%s\n' "$1" > "$TMP/p.lyx"; }
pol() { printf '%s\n' "$@" > "$TMP/policy"; }
auth() { printf '%s\n' 'unit auth;' "$@" > "$TMP/auth.lyx"; }
bau() { rm -f "$TMP/p"; timeout 120 "$LYXC" "$TMP/p.lyx" -I "$TMP" --std-path="$ROOT" -o "$TMP/p" --flow="$1" --flow-trust="$TMP/policy" "${@:2}" > "$TMP/p.log" 2>&1; RC=$?; }
geht() { if [ $RC = 0 ] && [ -x "$TMP/p" ] && grep -q '0 Verstoesse, 0 ungeprueft' "$TMP/p.log"; then ok "$1"; else nok "$1"; fi; }
faellt() { if [ $RC != 0 ] && [ ! -e "$TMP/p" ] && grep -q -- "$2" "$TMP/p.log"; then ok "$1"; else nok "$1"; fi; }

T='@confidential
pub type Password = pchar;
@local_only
@confidential
pub type Geheim = pchar;'
CHECK='pub fn pruefe(p: Password, k: pchar): bool { return StrEquals(p, k); }'
auth "$T" '@declassify(policy: "auth.ergebnis")' "$CHECK"
R="release auth.ergebnis fn=pruefe returns=bool lifts=confidential sinks=log purpose=audit owner=erika"
H() { echo "sha256=$(sha256sum "$TMP/auth.lyx" | cut -d' ' -f1)"; }
APP='import auth;
fn main(): int64 { var p: Password := "g"c; var ok: bool := pruefe(p, "x"c); PrintInt(ok as int64); return 0; }'

pol "$R $(H)"; src "$APP"; bau explicit; geht freigabe
bau strict; geht freigabe_strict
# ohne Freigabe-Attribut traegt das Ergebnis die Kennzeichnung weiter
auth "$T" "$CHECK"; src "$APP"; bau explicit; faellt ohne_attribut '^LYX-FLOW-001'
auth "$T" '@declassify(policy: "auth.ergebnis")' "$CHECK"
pol "# leer"; bau explicit; faellt policy_fehlt '^LYX-FLOW-007'
pol "${R/auth.ergebnis/auth.anderes} $(H)"; bau explicit; faellt policy_fremder_name '^LYX-FLOW-007'
pol "${R/fn=pruefe/fn=andere} $(H)"; bau explicit; faellt policy_fremde_funktion 'anderen Funktion'
pol "${R/returns=bool/returns=int64} $(H)"; bau explicit; faellt rueckgabe_schema 'ausserhalb des Schemas'
pol "$R sha256=$(printf x | sha256sum | cut -d' ' -f1)"; bau explicit; faellt hash_falsch 'weicht von der Policy ab'
pol "$R $(H) alles=ja"; bau explicit; faellt policy_unbekannt 'LYX-IFC-015'
pol "${R/lifts=confidential/lifts=alles} $(H)"; bau explicit; faellt dimension_unbekannt 'LYX-IFC-015'

# Selbstautorisierung: Aufrufer und Freigabe im selben Modul
pol "$R"
src "$T
@declassify(policy: \"auth.ergebnis\")
fn pruefe(p: Password, k: pchar): bool { return StrEquals(p, k); }
fn main(): int64 { var p: Password := \"g\"c; var ok: bool := pruefe(p, \"x\"c); PrintInt(ok as int64); return 0; }"
bau explicit; faellt selbstautorisierung 'Selbstautorisierung'

# ohne sha256 muss der Rumpf geprueft sein: eine Senke darin verbietet das
pol "$R"; auth "$T" 'var zaehler: int64 := 0;' '@declassify(policy: "auth.ergebnis")' 'pub fn pruefe(p: Password, k: pchar): bool { zaehler := zaehler + StrLen(p); return StrEquals(p, k); }'
src "$APP"; bau explicit; faellt seiteneffekt 'sha256= noetig'
# keine generische declassify(value)
src 'fn main(): int64 { var p: int64 := declassify(1); return 0; }'; bau explicit; faellt generisch "undefined function 'declassify'"

# jede Dimension einzeln: @local_only bleibt, wenn die Policy es nicht nennt
auth "$T" '@declassify(policy: "auth.ergebnis")' 'pub fn pruefe(p: Geheim, k: pchar): bool { return StrEquals(p, k); }'
NETZ='import auth;
fn main(): int64 { var p: Geheim := "g"c; var ok: bool := pruefe(p, "x"c); var fd: int64 := sys_socket(2, 2, 0); var b: int64 := ok as int64; sys_send(fd, b as pchar, 1, 0); return 0; }'
R2="${R/sinks=log/sinks=log,network}"
pol "$R2 $(H)"; src "$NETZ"; bau explicit; faellt local_only_bleibt '^LYX-FLOW-002'
pol "${R2/lifts=confidential/lifts=confidential,local_only} $(H)"; bau explicit; geht local_only_erlaubt
# erlaubte Senken: nur Log
pol "${R/lifts=confidential/lifts=confidential,local_only} $(H)"; bau explicit; faellt senke_nicht_erlaubt '^LYX-FLOW-002'

# geprueft ohne Hash: Rumpf ohne Senke, Grenze und Schreibzugriff
auth "$T" '@declassify(policy: "auth.ergebnis")' "$CHECK"; pol "$R"; src "$APP"; bau explicit; geht gepruefter_rumpf
# ueber eine Huelle ist die Herkunft offen: nicht genannte Verbote gelten
src 'import auth;
fn anmelden(p: Password) { var ok: bool := pruefe(p, "x"c); PrintInt(ok as int64); }
fn main(): int64 { var p: Password := "g"c; anmelden(p); return 0; }'; bau strict; faellt huelle_fail_closed "^LYX-FLOW-003"
pol "${R/lifts=confidential/lifts=confidential,no_log,local_only}"; bau strict; geht huelle_alle_dimensionen

# Belegbericht nennt die Freigabe
auth "$T" '@declassify(policy: "auth.ergebnis")' "$CHECK"; pol "$R $(H)"; src "$APP"
bau strict --evidence-report "$TMP/e.json"
if python3 -I -c 'import json,sys
o=[x for x in json.load(open(sys.argv[1]))["obligations"] if x["kind"]=="flow"][0]["flow"]["releases"]
assert len(o)==1 and "auth.ergebnis" in o[0] and "owner=erika" in o[0]' "$TMP/e.json" 2>/dev/null; then ok bericht; else nok bericht; fi
exit $FAIL
