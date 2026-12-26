#!/usr/bin/env bash
# tests/fdc_modell_3769_test.sh -- #3769: typisierte Testbeschreibung. Je Regel
# eine fehlerhafte Variante, die den konkreten Grund nennt, gegen die
# korrigierte Grundbeschreibung, die ihn nicht nennt (FDC-16).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$TMP" || exit 1

cat > c.lyx <<'LYX'
type Kasten = class { x: int64; };
fn fits(capacity: u64, used: u64, required: u64): bool { return required <= capacity - used; }
fn main(): int64 { if (fits(10, 2, 3)) { return 0; } return 1; }
LYX
cat > gut.fdc <<'FDC'
model kapazitaet version 3
symbol c.fits
input capacity: u64 [0 .. 100] unit bytes
input used: u64 [0 .. 100] unit bytes
input required: u64 [0 .. 100] unit bytes
assume used <= capacity owner "team-fsw" source "REQ-12"
trigger required > capacity - used
ensures result == (math(used) + math(required) <= math(capacity))
state Frei, Belegt
initial Frei
event Start, Ende
success Frei Start -> Belegt
ignore Frei Ende "kein Vorgang offen"
reject Belegt Start
success Belegt Ende -> Frei
FDC

lauf() { "$LYXC" --std-path="$ROOT" c.lyx -o c --fdc-model "$1" --evidence-report r.json > log 2>&1; }
stat_von() { python3 -c 'import json,sys
for p in json.load(open("r.json"))["obligations"]:
    if p["id"].endswith("/"+sys.argv[1]): print(p["status"])' "$1"; }

if lauf gut.fdc; then ok; else no "Grundbeschreibung" "$(cat log)"; fi
for a in fdc_domain fdc_trigger_1 fdc_reactions; do
  [ "$(stat_von $a)" = PASS ] && ok || no "$a PASS" "$(stat_von $a) $(grep LYX log)"
done
[ "$(stat_von fdc_ensures_1)" = PASS ] && ok || no "ensures PASS" "$(stat_von fdc_ensures_1) $(grep LYX log)"
for s in '"model_version": 3' '"owner": "team-fsw", "source": "REQ-12"' '"path": "fdc-model"' \
         '(Belegt, Start) -> Belegt reject' 'capacity [0..100]'; do
  grep -qF -- "$s" r.json && ok || no "Bericht $s" "fehlt"
done
grep -q 'LYX-FDC' log && no "Grundbeschreibung still" "$(grep LYX log)" || ok
# Erzeugnis mit und ohne Beschreibung bytegleich
cp c mit; "$LYXC" --std-path="$ROOT" c.lyx -o c > log 2>&1; cmp -s c mit && ok || no "bytegleich" "Beschreibung aendert das Programm"

# fehler <name> <sed> <Meldung>: Uebersetzung bricht ab
fehler() {
  sed "$2" gut.fdc > f.fdc; rm -f r.json
  cmp -s f.fdc gut.fdc && { no "$1" "Variante aendert nichts"; return; }
  if lauf f.fdc; then no "$1" "rc 0"; return; fi
  grep -qF -- "$3" log && ok || no "$1" "$(grep -m3 -E 'error|LYX' log)"
}
# offen <name> <sed> <Verpflichtung> <Status> <Grund>
offen() {
  sed "$2" gut.fdc > f.fdc; rm -f r.json
  cmp -s f.fdc gut.fdc && { no "$1" "Variante aendert nichts"; return; }
  lauf f.fdc || { no "$1" "$(cat log)"; return; }
  [ "$(stat_von $3)" = "$4" ] && grep -qF -- "$5" log && ok || no "$1" "$(stat_von $3) $(grep -m3 LYX log)"
}

fehler "unbekannter Name im Ausdruck" 's/required > capacity - used/required > kapazitaet - used/' "unbekannter Name: kapazitaet"
fehler "unbekannter Parameter" 's/^input used:/input benutzt:/' "unbekannter Name, kein Parameter: benutzt"
fehler "unbekanntes Symbol" 's/symbol c.fits/symbol c.passt/' "unbekannter Name: c.passt"
fehler "falsche Zielart" 's/symbol c.fits/symbol c.Kasten/' "LYX-FDC-004: falsche Zielart"
fehler "doppelte Eingabe" 's/^input used.*/&\n&/' "LYX-FDC-005: doppelte Eingabe: used"
fehler "widerspruechliche Reaktionen" 's/^reject Belegt Start/&\nsuccess Belegt Start -> Frei/' "zwei Reaktionen fuer dasselbe Paar"
fehler "Einheitenfehler" 's/\(input used: .*\) unit bytes/\1 unit words/' "Einheitenfehler"
fehler "Typ passt nicht" 's/input used: u64/input used: u32/' "Typ passt nicht zur Signatur"
fehler "Produkt zweier Variablen" 's/required > capacity - used/required * used > capacity/' "Multiplikation nur mit Konstanten"
fehler "Aufruf" 's/required > capacity - used/fits(1) == true/' "unbekannter Name: fits"
fehler "result ausserhalb ensures" 's/required > capacity - used/result == true/' "result ist nur in ensures erlaubt"
fehler "Annahme ohne Quelle" 's/ source "REQ-12"//' "erwartet 'source'"
fehler "ignore ohne Begruendung" 's/^ignore Frei Ende .*/ignore Frei Ende/' "ignore (Begruendung) braucht"
fehler "unbekannte Anweisung" 's/^trigger/verlange/' "unbekannte Anweisung: verlange"
fehler "Parameter ohne input" '/^input required/d; /^trigger/d; /^ensures/d' "jeder Parameter braucht genau eine input-Zeile"
fehler "degrade ohne Frist" 's/^reject Belegt Start/degrade Belegt Start -> Frei outputs "x"/' "erwartet 'deadline'"

offen "leere Domaene" 's/\(input used: u64\) \[0 .. 100\]/\1 [5 .. 4]/' fdc_domain FAIL "leere Domaene: used"
offen "widerspruechliche Annahmen" 's/^assume .*/&\nassume used > capacity owner "a" source "b"/' fdc_domain FAIL "widerspruechliche Annahmen"
offen "unerreichbarer Ausloeser" 's/^trigger .*/trigger used > capacity/' fdc_trigger_1 FAIL "unerreichbarer Ausloeser"
# u64 ohne Grenzen ist nie vollstaendig: kein Beweis der Leere, nie PASS
offen "kein Zeuge im Budget" 's/ \[0 .. 100\]//; s/^trigger .*/trigger used > capacity/' fdc_trigger_1 UNPROVEN "kein Zeuge im Budget"
offen "fehlende Reaktion" '/^success Belegt Ende/d' fdc_reactions UNPROVEN "keine Reaktion fuer (Belegt, Ende)"
# ein ungueltiges Modell sperrt PASS auch fuer die uebrigen Verpflichtungen
sed 's/^trigger .*/trigger used > capacity/' gut.fdc > f.fdc; lauf f.fdc
[ "$(stat_von fdc_domain)" = UNPROVEN ] && [ "$(stat_von fdc_reactions)" = UNPROVEN ] && ok || no "Sperre" "$(stat_von fdc_domain) $(stat_von fdc_reactions)"
# unerreichbarer Zustand braucht keine Reaktion
sed 's/^state .*/state Frei, Belegt, Nie/' gut.fdc > f.fdc; lauf f.fdc; [ "$(stat_von fdc_reactions)" = PASS ] && ok || no "unerreichbarer Zustand" "$(grep LYX log)"
# degradierter Betrieb, vollstaendig modelliert
sed 's/^reject Belegt Start/degrade Belegt Start -> Frei outputs "Warnton" deadline 3 takte return "Ende" responsible "fsw"/' gut.fdc > f.fdc
lauf f.fdc && [ "$(stat_von fdc_reactions)" = PASS ] && grep -q 'degrade: outputs Warnton' r.json && grep -q '"deadline": "3 takte; "' r.json && grep -q '"events": "Start, Ende"' r.json && ok || no "degrade" "$(grep -m3 LYX log)"
# int64-Ueberlauf im Pruefer ist kein PASS
offen "Ueberlauf im Pruefer" 's/^trigger .*/trigger required + 9223372036854775807 + 9223372036854775807 > used/' fdc_trigger_1 UNPROVEN "Ueberlauf im Pruefer"
fehler "ohne Einheit gegen Einheit" 's/\(input used: .*\) unit bytes/\1/' "gegen ohne Einheit"
offen "ohne state und event" '/^state/,$d' fdc_reactions UNPROVEN "weder state noch event"
[ "$(stat_von fdc_domain)" = PASS ] && ok || no "ohne Automat bleibt die Domaene PASS" "$(stat_von fdc_domain)"
# Methode, generisch: laut abgewiesen, nie still an eine gebunden
printf 'fn f(a: u8): bool { return true; }\nfn g<T>(a: u8): bool { return true; }\ntype K = class { x: int64; fn m(): bool { return true; } };\nfn main(): int64 { return 0; }\n' > o.lyx
bind() { printf 'model m version 1\nsymbol o.%s\n' "$1" > o.fdc; "$LYXC" --std-path="$ROOT" o.lyx -o o --fdc-model o.fdc > log 2>&1 && { no "$1" "rc 0"; return; }; grep -qF -- "$2" log && ok || no "$1" "$(grep -m2 -E 'LYX|error' log)"; }
bind g "generische Funktion"
bind K.m "Methoden werden nicht geprueft"

# 17 Parameter: abgewiesen, nicht ueber die Tabellen geschrieben
{ printf 'fn viele('; for i in $(seq 1 16); do printf 'p%s: u8, ' $i; done; printf 'p17: u8): bool { return true; }\nfn main(): int64 { return 0; }\n'; } > v.lyx
{ printf 'model m version 1\nsymbol v.viele\n'; for i in $(seq 1 17); do printf 'input p%s: u8\n' $i; done; } > v.fdc
( ulimit -v 8000000; "$LYXC" --std-path="$ROOT" v.lyx -o v --fdc-model v.fdc > log 2>&1 ); rc=$?
[ $rc -eq 1 ] && grep -q "hoechstens 16 Parameter" log && ok || no "17 Parameter" "rc=$rc $(grep -m2 LYX log)"
# Schalter ohne Pfad / doppelt
"$LYXC" --std-path="$ROOT" c.lyx -o c --fdc-model > log 2>&1; [ $? -ne 0 ] && grep -q "braucht einen Pfad" log && ok || no "ohne Pfad" "$(tail -2 log)"
"$LYXC" --std-path="$ROOT" c.lyx -o c --fdc-model gut.fdc --fdc-model gut.fdc > log 2>&1; [ $? -ne 0 ] && grep -q "steht doppelt" log && ok || no "Schalter doppelt" "$(tail -2 log)"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
