#!/usr/bin/env bash
# tests/ifc_infra_3723_test.sh -- @personal_data, @purpose, @storage,
# @retention: Schnittmenge an der Senke, LYX-FLOW-005/006, Register aus
# --flow-trust, Laufzeitanforderungen im Bericht (#3723).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
ok()  { echo "PASS $1"; }
nok() { echo "FAIL $1: rc $RC $(grep -m6 -e LYX -e IFC -e rror "$TMP/p.log")"; FAIL=1; }
src() { printf '%s\n' "$1" > "$TMP/p.lyx"; }
pol() { printf '%s\n' "$@" > "$TMP/policy"; }
bau() { rm -f "$TMP/p"; timeout 120 "$LYXC" "$TMP/p.lyx" -I "$TMP" --std-path="$ROOT" -o "$TMP/p" --flow="$1" --flow-trust="$TMP/policy" "${@:2}" > "$TMP/p.log" 2>&1; RC=$?; }
geht() { if [ $RC = 0 ] && [ -x "$TMP/p" ] && grep -q '0 Verstoesse, 0 ungeprueft' "$TMP/p.log"; then ok "$1"; else nok "$1"; fi; }
faellt() { if [ $RC != 0 ] && [ ! -e "$TMP/p" ] && grep -q -- "$2" "$TMP/p.log"; then ok "$1"; else nok "$1"; fi; }

REG=('purpose invoice' 'purpose marketing' 'region eu_only' 'region us')
T='@personal_data
@purpose("invoice")
@storage(eu_only)
@retention(days: 30)
type Kunde = pchar;
@purpose("marketing")
type Werbung = pchar;
@purpose("invoice,marketing")
type Beides = pchar;
@retention(days: 10)
type Kurz = pchar;
@retention(days: 90, anchor: "vertragsende")
type Vertrag = pchar;
@flow_sink(kind: "network", data: [0])
fn ablegen(s: pchar) { }'
m() { src "$T
fn main(): int64 { $1 return 0; }"; }
K='var k: Kunde := "k"c;'
ZIEL='sink ablegen purpose=invoice region=eu_only'

pol "${REG[@]}" "$ZIEL"
m "$K ablegen(k);"; bau explicit; geht zweck_und_region
m "$K PrintLn(k);"; bau explicit; faellt senke_ohne_zweck '^LYX-FLOW-005'
pol "${REG[@]}" 'sink ablegen purpose=marketing region=eu_only'
m "$K ablegen(k);"; bau explicit; faellt zweck_falsch '^LYX-FLOW-005'
pol "${REG[@]}" 'sink ablegen purpose=invoice region=us'
m "$K ablegen(k);"; bau explicit; faellt region_falsch '^LYX-FLOW-006'
pol "${REG[@]}" 'sink ablegen purpose=invoice'
m "$K ablegen(k);"; bau explicit; faellt region_fehlt '^LYX-FLOW-006'
# 15.1: gemischte Daten mit unvereinbaren Zwecken
pol "${REG[@]}" "$ZIEL"
m "$K var w: Werbung := \"w\"c; var m: pchar := StrConcat(k, w); ablegen(m);"; bau explicit; faellt gemischt '^LYX-FLOW-005'
# Schnittmenge: {invoice} und {invoice, marketing} = {invoice}
m "$K var b: Beides := \"b\"c; var m: pchar := StrConcat(k, b); ablegen(m);"; bau explicit; geht schnittmenge
# Frist: das fruehere Datum gilt; verschiedene Anker sind unvergleichbar
m "$K var q: Kurz := \"q\"c; var m: pchar := StrConcat(k, q); ablegen(m);"; bau explicit --evidence-report "$TMP/e.json"; geht frist_min
if python3 -I -c 'import json,sys
r=[x for x in json.load(open(sys.argv[1]))["obligations"] if x["kind"]=="flow"][0]["flow"]["runtime_requirements"]
assert "retention.capture=10@ablegen" in r, r
assert any(x.startswith("label personal;purpose=invoice;region=eu_only;days=30") for x in r), r' "$TMP/e.json"; then ok anforderungen; else nok anforderungen; fi
m "$K var v: Vertrag := \"v\"c; var m: pchar := StrConcat(k, v); ablegen(m);"; bau explicit; faellt frist_anker 'unvergleichbare Fristregeln'
# Huelle ohne Typ und zweite Senke: keine Freigabe durch den ersten Namen
pol "${REG[@]}" "$ZIEL"
src "$T
@flow_sink(kind: \"network\", data: [0])
fn weg(s: pchar) { }
fn huelle(s: pchar) { ablegen(s); }
fn doppelt(s: pchar) { ablegen(s); weg(s); }
fn main(): int64 { $K huelle(k); return 0; }"; bau explicit; geht huelle
sed -i 's/huelle(k); return/doppelt(k); return/' "$TMP/p.lyx"; bau explicit; faellt zweite_senke '^LYX-FLOW-005'

# kein Modul erfindet Zweck oder Region
pol 'purpose marketing' 'region eu_only'
m "$K"; bau explicit; faellt zweck_unregistriert 'LYX-IFC-018.*purpose invoice'
pol 'purpose invoice' 'purpose marketing'
m "$K"; bau explicit; faellt region_unregistriert 'LYX-IFC-018.*region eu_only'
pol "${REG[@]}"
src '@storage(eu_only)
@storage(us)
type K = pchar;
fn main(): int64 { return 0; }'; bau explicit; faellt doppelt 'LYX-IFC-001'
src '@retention(tage: 3)
type K = pchar;
fn main(): int64 { return 0; }'; bau explicit; faellt form 'LYX-IFC-019'
# an unbekannter Grenze zaehlt die Kennzeichnung
src "$T
@cap(system.exit)
extern fn puts(s: pchar): int32 link \"libc.so.6\";
fn main(): int64 { $K puts(k); return 0; }"; bau strict; faellt grenze '^LYX-FLOW-004'

# ueber eine .lyu: die Bitnummern werden auf die eigenen abgebildet
printf '%s\n' 'unit daten;' '@purpose("invoice")' 'pub type Posten = pchar;' 'pub fn kopie(p: Posten): pchar { return p; }' > "$TMP/daten.lyx"
pol "${REG[@]}" "$ZIEL"
if (cd "$TMP" && timeout 120 "$LYXC" daten.lyx --compile-unit -o daten.lyu --std-path="$ROOT" --flow=explicit --flow-trust=policy > u.log 2>&1) && mv "$TMP/daten.lyx" "$TMP/daten.quelle"; then
  U='import daten;
@purpose("marketing")
type Werbung = pchar;
@flow_sink(kind: "network", data: [0])
fn ablegen(s: pchar) { }
fn main(): int64 { var p: Posten := "p"c; ablegen(kopie(p)); return 0; }'
  src "$U"; bau explicit; if grep -q '^LYX-FLOW-005' "$TMP/p.log"; then nok lyu_passend; else ok lyu_passend; fi
  pol "${REG[@]}" 'sink ablegen purpose=marketing'
  src "$U"; bau explicit; if grep -q '^LYX-FLOW-005' "$TMP/p.log"; then ok lyu_falsch; else nok lyu_falsch; fi
else
  RC=1; cp "$TMP/u.log" "$TMP/p.log"; nok lyu_bau
fi
exit $FAIL
