#!/usr/bin/env bash
# tests/ifc_strikt_3720_test.sh -- --flow=strict schliesst jede Grenze ohne
# Beleg; Vertraege mit Bibliothekshash, vertraute Units mit Hash, befristete
# Ausnahmen (--flow-trust, #3720).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
LIBC="$(ldd /bin/sh | awk '/libc\.so\.6/ {print $3; exit}')"
if [ ! -r "$LIBC" ]; then echo "HINWEIS: libc.so.6 nicht gefunden"; exit 0; fi
cp "$LIBC" "$TMP/libc.so.6"
SHA="$(sha256sum "$TMP/libc.so.6" | cut -d' ' -f1)"
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: rc $RC $(grep -m6 -e LYX -e IFC -e rror "$TMP/p.log")"; FAIL=1; }
src() { printf '%s\n' "$1" > "$TMP/p.lyx"; }
pol() { printf '%s\n' "$@" > "$TMP/policy"; }
bau() { rm -f "$TMP/p"; (cd "$TMP" && timeout 120 "$LYXC" "$TMP/p.lyx" -I "$TMP" --std-path="$ROOT" -o "$TMP/p" "$@") > "$TMP/p.log" 2>&1; RC=$?; }
mit() { bau --flow="$1" --flow-trust="$TMP/policy" "${@:2}"; }
# geht NAME [MUSTER]: rc 0 und Erzeugnis; das Muster muss vorkommen.
geht() { if [ $RC = 0 ] && [ -x "$TMP/p" ] && grep -q -- "${2:-IFC-Profil}" "$TMP/p.log"; then ok "$1"; else nok "$1"; fi; }
# faellt NAME MUSTER: abgewiesen, ohne Erzeugnis.
faellt() { if [ $RC != 0 ] && [ ! -e "$TMP/p" ] && grep -q -- "$2" "$TMP/p.log"; then ok "$1"; else nok "$1"; fi; }

C="contract puts link=libc.so.6 lib=libc.so.6 sha256=$SHA abi=sysv64 params=1 owner=team-a"
kopf='@confidential
type Password = pchar;
@cap(system.exit)
extern fn puts(s: pchar): int32 link "libc.so.6";'
geheim="$kopf
fn main(): int64 { var p: Password := \"g\"c; puts(p); return 0; }"
offen="$kopf
fn main(): int64 { puts(\"hallo\"c); return 0; }"

# 15.1: unbekannter FFI-Aufruf mit geschuetztem Argument
src "$geheim"; bau --flow=strict; faellt ffi_geheim '^LYX-FLOW-004'
# ... auch ohne Geheimnis ist die Grenze offen; explicit laesst sie zu
src "$offen"; bau --flow=strict; faellt ffi_offen 'ungepruefte Grenze ohne Vertrag'
src "$offen"; bau --flow=explicit; geht ffi_offen_explicit 'IFC-Vertrauensannahme'

pol "# Vertrag" "$C"
src "$offen"; mit strict; geht vertrag 'IFC-Vertrag: extern fn puts owner=team-a'
pol "$C log=0"
src "$geheim"; mit strict; faellt vertrag_senke '^LYX-FLOW-001'
src "$offen"; mit strict; geht vertrag_senke_offen '0 Verstoesse, 0 ungeprueft'
# ohne Senke im Vertrag darf das Geheimnis hinein
pol "$C"
src "$geheim"; mit strict; geht vertrag_ohne_senke '0 Verstoesse, 0 ungeprueft'

pol "${C/params=1/params=2}"
src "$offen"; mit strict; faellt vertrag_params 'LYX-IFC-016'
pol "${C/link=libc.so.6/link=libm.so.6}"
src "$offen"; mit strict; faellt vertrag_link 'LYX-IFC-016'
# Wechsel der Bibliothek macht den Vertrag ungueltig
pol "$C"; printf x >> "$TMP/libc.so.6"
src "$offen"; mit strict; faellt bibliothek_geaendert 'LYX-IFC-016.*SHA-256'
cp "$LIBC" "$TMP/libc.so.6"

A="code=LYX-FLOW-004 owner=erika reason=Umstellung"
pol "exception p.lyx:main $A until=2999-12-31"
src "$geheim"; mit strict; geht ausnahme '^IFC-Ausnahme LYX-FLOW-004 .*owner=erika until=2999-12-31 reason=Umstellung'
if grep -q 'durch Ausnahme -- UNPROVEN' "$TMP/p.log"; then ok ausnahme_unproven; else nok ausnahme_unproven; fi
pol "exception p.lyx:anders $A until=2999-12-31"
src "$geheim"; mit strict; faellt ausnahme_andere_funktion '^LYX-FLOW-004'
pol "exception q.lyx $A until=2999-12-31"
src "$geheim"; mit strict; faellt ausnahme_andere_datei '^LYX-FLOW-004'
pol "exception p.lyx $A until=2000-01-01"
src "$offen"; mit explicit; faellt ausnahme_abgelaufen 'LYX-IFC-017'
pol "exception p.lyx ${A/004/001} until=2999-12-31"
src "$offen"; mit strict; faellt ausnahme_nur_004 'LYX-IFC-015'
pol "erlaube alles"
src "$offen"; mit strict; faellt zeile_unbekannt 'LYX-IFC-015'
pol "exception p.lyx $A until=2999-12-31 alles=ja"
src "$offen"; mit strict; faellt schluessel_unbekannt 'LYX-IFC-015'
pol "trust p.lyx owner=a"
src "$offen"; mit strict; faellt ohne_hash 'LYX-IFC-015'
src "$offen"; bau --flow-trust="$TMP/policy"; faellt ohne_flow 'LYX-IFC-009'

# vertraute Unit: nur mit passendem Hash
printf '%s\n' 'unit roh;' 'pub fn kopiere(p: int64): int64 { return peek8(p); }' > "$TMP/roh.lyx"
RH="$(sha256sum "$TMP/roh.lyx" | cut -d' ' -f1)"
roh='import roh;
@confidential
type Password = pchar;
fn main(): int64 { var p: Password := "g"c; var x: int64 := kopiere(p as int64); return 0; }'
src "$roh"; bau --flow=strict; faellt unit_ohne_trust '^LYX-FLOW-004'
pol "trust roh.lyx sha256=$RH owner=team-b"
src "$roh"; mit strict; geht unit_trust '0 Verstoesse, 0 ungeprueft'
echo '// geaendert' >> "$TMP/roh.lyx"
src "$roh"; mit strict; faellt unit_geaendert 'LYX-IFC-016'

# Belegbericht: Ausnahme sichtbar, kein striktes Audit
beleg() { python3 -I -c 'import json,sys
o=[x for x in json.load(open(sys.argv[1]))["obligations"] if x["kind"]=="flow"][0]
print(o["status"], o["flow"]["profile"], o["flow"]["strict_audit"], len(o["flow"]["exceptions"]), len(o["flow"]["trusted_boundaries"]))' "$TMP/e.json" 2>/dev/null; }
pol "exception p.lyx $A until=2999-12-31"
src "$geheim"; mit strict --evidence-report "$TMP/e.json"
if [ "$(beleg)" = "UNPROVEN strict False 1 0" ]; then ok bericht_ausnahme; else nok "bericht_ausnahme $(beleg)"; fi
pol "$C"
src "$offen"; mit strict --evidence-report "$TMP/e.json"
if [ "$(beleg)" = "PASS strict True 0 1" ]; then ok bericht_vertrag; else nok "bericht_vertrag $(beleg)"; fi
exit $FAIL
