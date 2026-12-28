#!/usr/bin/env bash
# tests/fdc_kapazitaet_3771_test.sh -- #3771: Kapazitaetsbilanz am Rumpf
# (R01-R03, die vier Zeilen aus Konzept 4.1, Zwischenbelegung, Ruecknahme,
# getrennte Ressourcen, gemeinsam genutzte Ressource).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$TMP" || exit 1

# Die sichere Folge aus Konzept 4.1.
GUT='  if (used > capacity) { return false; }
  if (n > used / 2) { return false; }
  if (used - 2 * n >= capacity) { return false; }
  used := used - 2 * n;
  used := used + 1;
  return true;'
rumpf() { printf 'var used: u32 := 0;\nfn compare(capacity: u32, n: u32): bool {\n%s\n}\nfn main(): int64 { return 0; }\n' "$1" > g.lyx; }
# modell <Bereich capacity> <Bereich used> <Bereich n> [Zusatz]
modell() {
  cat > m.fdc <<FDC
model opstack version 1
symbol g.compare
input capacity: u32 $1
input n: u32 $3
global used: u32 $2
resource opstack state used capacity capacity take 2 * n put 1 accept result $4
FDC
}
# pruefe <name> <Status> <Art> <Text|""> [Verpflichtung]
pruefe() {
  rm -f r.json
  timeout 300 "$LYXC" --std-path="$ROOT" g.lyx -o g --fdc-model m.fdc --evidence-report r.json > log 2>&1 \
    || { no "$1" "rc $? $(grep -m3 -E 'error|LYX' log)"; return; }
  got="$(python3 -c 'import json,sys
for p in json.load(open("r.json"))["obligations"]:
    if p["id"].endswith("/"+sys.argv[1]): print(p["status"], p["evidence_kind"] or "-")' "${5:-fdc_resource_opstack}")"
  [ "$got" = "$2 $3" ] || { no "$1" "erwartet $2 $3, ist $got: $(grep -m3 resource log)"; return; }
  [ -z "$4" ] || grep -qF -- "$4" log || { no "$1" "Meldung '$4' fehlt: $(grep -m3 resource log)"; return; }
  ok
}
fest() { printf '[%s .. %s]' "$1" "$1"; }

# ── Die vier Zeilen aus Konzept 4.1 (C = 65535) ────────────────────────────
rumpf "$GUT"
for z in "65535 0" "65534 0" "65535 1" "1 1"; do
  read -r u n <<< "$z"
  modell "$(fest 65535)" "$(fest $u)" "$(fest $n)"
  pruefe "Zeile U=$u n=$n" PASS EXHAUSTIVE ""
  # gemessen am uebersetzten Programm: Ausgang und Stand
  case "$z" in
    "65535 0") soll="0 65535" ;; "65534 0") soll="1 65535" ;;
    "65535 1") soll="1 65534" ;; "1 1") soll="0 1" ;;
  esac
  printf 'import std.io;\nvar used: u32 := 0;\nfn compare(capacity: u32, n: u32): bool {\n%s\n}\nfn main(): int64 { used := %s; var r: bool := compare(65535, %s); PrintLn(StrConcat(IntToStr(r as int64), StrConcat(" ", IntToStr(used as int64)))); return 0; }\n' "$GUT" "$u" "$n" > l.lyx
  "$LYXC" --std-path="$ROOT" l.lyx -o l > log 2>&1 && ist="$(./l)" || ist="Bau"
  [ "$ist" = "$soll" ] && ok || no "Lauf U=$u n=$n" "erwartet '$soll', ist '$ist'"
done
# ganzer Bereich: Beweis, dann kleine Domaene vollstaendig
modell "" "" ""
pruefe "u32 ganzer Bereich" PASS STATIC_PROOF ""
modell "[0 .. 15]" "[0 .. 15]" "[0 .. 15]"
pruefe "Domaene 0..15" PASS EXHAUSTIVE ""

# ── R01: volle Kapazitaet, n=0, Ausgabepruefung fehlt ──────────────────────
rumpf "${GUT/  if (used - 2 \* n >= capacity) \{ return false; \}/}"
modell "$(fest 65535)" "$(fest 65535)" "$(fest 0)"
pruefe "R01 ohne Ausgabepruefung" FAIL EXHAUSTIVE "Zwischenbelegung 65536 ausserhalb 0..65535"
grep -qF 'Zeuge capacity=65535 n=0 used=65535' r.json && ok || no "R01 Zeuge" "fehlt"
# ── R02: ein Byte frei, n=0, Ausgabe 1: Erfolg am Limit ────────────────────
rumpf "${GUT/>= capacity/>= capacity - 1}"
modell "$(fest 65535)" "$(fest 65534)" "$(fest 0)"
pruefe "R02 Grenze um eins verschoben" FAIL EXHAUSTIVE "abgelehnt, obwohl"
rumpf "${GUT/>= capacity/> capacity}"
modell "" "" ""
pruefe "Grenze > statt >=" FAIL TESTED "Zwischenbelegung"
# ── R03: zu wenig Eingabe (die Zeile U=1 n=1 oben); ohne Eingabepruefung und mit
# vorzeichenbehaftetem Ausgabevergleich wird der Stand unterlaufen ─────────
OHNE="${GUT/  if (n > used \/ 2) \{ return false; \}/}"
rumpf "${OHNE/used - 2 \* n >= capacity/(used - 2 * n) as i64 >= capacity as i64}"
modell "$(fest 65535)" "$(fest 1)" "$(fest 1)"
pruefe "R03 ohne Eingabepruefung" FAIL EXHAUSTIVE "Zwischenbelegung 4294967295"

# ── Zwischenbelegung: erst schreiben, dann entnehmen ───────────────────────
rumpf '  if (used > capacity) { return false; }
  if (n > used / 2) { return false; }
  if (used - 2 * n >= capacity) { return false; }
  used := used + 1;
  used := used - 2 * n;
  return true;'
modell "$(fest 8)" "$(fest 8)" "$(fest 1)"
pruefe "U+P vor der Entnahme" FAIL EXHAUSTIVE "Zwischenbelegung 9 ausserhalb 0..8"
# mit ausreichender Kapazitaet fuer U+P waere nur der Endstand richtig
# ── Teilaenderung und Ruecknahme ───────────────────────────────────────────
TEIL='  if (used > capacity) { return false; }
  if (n > used / 2) { return false; }
  used := used - 2 * n;
  if (used >= capacity) { return false; }
  used := used + 1;
  return true;'
rumpf "$TEIL"
modell "$(fest 8)" "$(fest 8)" "$(fest 0)"
pruefe "Ablehnung nach Teilaenderung (n=0 unveraendert)" PASS EXHAUSTIVE ""
# Konzept: Ablehnung nach der Entnahme ist nur mit Ruecknahme zulaessig.
zwei() {
  printf 'var used: u32 := 0;\nfn zwei(capacity: u32, n: u32, m: u32): bool {\n  if (used > capacity) { return false; }\n  if (n > used) { return false; }\n  used := used - n;\n  if (m > capacity - used) { %s return false; }\n  used := used + m;\n  return true;\n}\nfn main(): int64 { return 0; }\n' "$1" > g.lyx
  { printf 'model q version 1\nsymbol g.zwei\ninput capacity: u32 %s\ninput n: u32 %s\ninput m: u32 %s\nglobal used: u32 %s\n' "$2" "$2" "$2" "$2"
    printf 'resource opstack state used capacity capacity take n put m accept result\n'; } > m.fdc
}
zwei "" ""
pruefe "Teilaenderung ohne Ruecknahme" FAIL TESTED "Ablehnung mit Teilaenderung: Stand"
zwei "used := used + n;" ""
pruefe "belegte Ruecknahme, ganzer Bereich" PASS STATIC_PROOF ""
zwei "used := used + n;" "[0 .. 7]"
pruefe "belegte Ruecknahme, vollstaendig" PASS EXHAUSTIVE ""
zwei "used := used + n - 1;" ""
pruefe "Ruecknahme um eins falsch" FAIL TESTED ""

# Falscher Endstand
rumpf "${GUT/used := used + 1;/used := used + 0;}"
modell "" "" ""
pruefe "Ergebnis nicht gespeichert" FAIL TESTED "falscher Endstand"

# ── Gemeinsam genutzte Ressource: Vorabvergleich genuegt nicht ─────────────
rumpf "$GUT"
modell "" "" "" shared
pruefe "shared" UNPROVEN - "Reservierung"
# shared, aber schon einzeln falsch: trotzdem FAIL
rumpf "${GUT/>= capacity/> capacity}"
pruefe "shared und falsch" FAIL TESTED "Zwischenbelegung"

# ── Reservierung unter einer Sperre (`shared lock <name>`) ─────────────────
# sperr <Rumpf> [Zusatz ausserhalb der Funktion] [Deklaration Sperre]
sperr() {
  printf '%s\nvar used: u32 := 0;\nfn compare(capacity: u32, n: u32): bool {\n%s\n}\n%s\nfn main(): int64 { return 0; }\n' "${3:-var lk: int64 := 0;}" "$1" "$2" > g.lyx
}
modell "" "" "" "shared lock lk"
sed -i 's/take 2 \* n/take 0/' m.fdc
AN='  while (atomic_cas(@lk, 0, 1) != 0) { cpu_pause(); }'
AB='atomic_store(@lk, 0);'
KERN="  if (used >= capacity) { $AB return false; }
  used := used + 1;"
SICHER="$AN
$KERN
  $AB
  return true;"
LESER="fn stand(): u32 {
$AN
  var v: u32 := used;
  $AB
  return v;
}"
sperr "$SICHER" "$LESER"
pruefe "Sperre" PASS STATIC_PROOF ""
grep -qF 'nur unter der Sperre' r.json && ok || no "Sperre Annahme" "fehlt"
grep -qF 'kein weiterer Schreiber' r.json && no "Sperre Annahme" "alte Annahme steht noch" || ok
sperr "${SICHER/$AN/}" ""
pruefe "ohne Sperren" UNPROVEN - "ohne Sperre"
sperr "$AN
  if (used >= capacity) { $AB return false; }
  $AB
  used := used + 1;
  return true;" ""
pruefe "Freigabe vor dem Schreiben" UNPROVEN - "ohne Sperre"
sperr "$AN
  if (used >= capacity) { $AB return false; }
  $AB
$AN
  used := used + 1;
  $AB
  return true;" ""
pruefe "zweimal gesperrt" UNPROVEN - "zweites Sperren"
sperr "${SICHER/$AB return false;/return false;}" ""
pruefe "return mit Sperre" UNPROVEN - "gehaltener Sperre"
sperr "$SICHER" "fn leeren() { used := 0; }"
pruefe "fremder Schreiber" UNPROVEN - "ausserhalb der Sperre auf used"
sperr "$SICHER" "fn brechen() { $AB }"
pruefe "fremdes Freigeben" UNPROVEN - "ausserhalb der Sperre auf lk"
sperr "$SICHER" "fn zeiger(): int64 {
$AN
  var p: int64 := @used;
  $AB
  return p;
}"
pruefe "Adresse des Stands" UNPROVEN - "ausserhalb der Sperre auf used"
sperr "$SICHER" "fn f(x: bool) {
$AN
  if (x) { $AB }
  used := 0;
  $AB
}"
pruefe "bedingte Freigabe im Fremdpfad" UNPROVEN - "ausserhalb der Sperre"
# #4135: Schreiben ueber Zeigerrechnung, ohne den Stand zu nennen
sperr "$SICHER" "var pad: int64 := 0;
fn roh() { poke64(@pad + 8, 9); }"
pruefe "Zeigerrechnung von Nachbarvariable" UNPROVEN - "Adresse der Modulvariable pad"
sperr "$SICHER" "var feld: [4]int64;
fn roh() { poke64(@feld[0] - 8, 9); }"
pruefe "Zeigerrechnung von Feldelement" UNPROVEN - "Adresse der Modulvariable feld"
sperr "$SICHER" "fn roh(): int64 { var l: int64 := 0; poke64(@l, 9); return l; }"
pruefe "Adresse eines Locals bleibt erlaubt" PASS STATIC_PROOF ""
sperr "$SICHER" "" "var lk: u32 := 0;"
pruefe "Sperre u32" UNPROVEN - "8 Byte"
sperr "$SICHER" ""; sed -i 's/^var used/pub var used/' g.lyx
pruefe "pub-Stand" UNPROVEN - "pub-Variable"
sperr "${SICHER/$AN/  var a: int64 := atomic_cas(@lk, 0, 1);}" ""
pruefe "cas ohne Schleife" UNSUPPORTED - "Aufruf"
sperr "${SICHER/used >= capacity/used > capacity}" ""
pruefe "Sperre und Grenze falsch" FAIL TESTED "Zwischenbelegung"

# Jede global-Zeile steht unter der Sperre, auch eine Kapazitaet als Modulvariable.
printf 'var lk: int64 := 0;\nvar used: u32 := 0;\nvar grenze: u32 := 4;\nfn compare(capacity: u32, n: u32): bool {\n  var c: u32 := grenze;\n%s\n  if (used >= c) { atomic_store(@lk, 0); return false; }\n  used := used + 1;\n  atomic_store(@lk, 0);\n  return true;\n}\nfn setzen(x: u32) { grenze := x; }\nfn main(): int64 { return 0; }\n' "$AN" > g.lyx
cat > m.fdc <<'FDC'
model opstack version 1
symbol g.compare
input capacity: u32
input n: u32
global used: u32 [0 .. 7]
global grenze: u32 [0 .. 7]
assume used <= grenze owner "a" source "b"
resource opstack state used capacity grenze take 0 put 1 accept result shared lock lk
FDC
pruefe "Kapazitaet ohne Sperre gelesen" UNPROVEN - "ohne Sperre"
# ensures bekommt kein PASS, wenn die Sperrdisziplin verletzt ist.
sperr "${SICHER/$AB return false;/return false;}" ""
modell "" "" "" "shared lock lk"
sed -i 's/take 2 \* n/take 0/' m.fdc; echo 'ensures result == result' >> m.fdc
pruefe "ensures bei gehaltener Sperre" UNPROVEN - "gehaltener Sperre" fdc_ensures_1

# ── Operandenspeicher, Queue, Stack: getrennte Ressourcen-IDs ──────────────
cat > g.lyx <<'LYX'
var ops: u32 := 0;
var queue: u32 := 0;
var stapel: u32 := 0;
fn schritt(cap: u32): bool {
  if (ops >= cap) { return false; }
  if (queue >= cap) { return false; }
  if (stapel >= cap) { return false; }
  ops := ops + 1;
  queue := queue + 1;
  stapel := stapel + 1;
  return true;
}
fn main(): int64 { return 0; }
LYX
cat > m.fdc <<'FDC'
model drei version 1
symbol g.schritt
input cap: u32 [0 .. 7]
global ops: u32 [0 .. 7]
global queue: u32 [0 .. 7]
global stapel: u32 [0 .. 7]
assume ops <= cap owner "a" source "b"
assume queue <= cap owner "a" source "b"
assume stapel <= cap owner "a" source "b"
resource operanden state ops capacity cap take 0 put 1 accept result
resource queue state queue capacity cap take 0 put 1 accept result
resource stapel state stapel capacity cap take 0 put 1 accept result
FDC
for a in operanden queue stapel; do pruefe "korrekt: $a" PASS EXHAUSTIVE "" fdc_resource_$a; done
grep -qF 'kein weiterer Schreiber' r.json && ok || no "Annahme Exklusivitaet" "fehlt im Bericht"
sed -i 's/^  if (queue >= cap) { return false; }$//' g.lyx
pruefe "ohne Queue-Pruefung" FAIL EXHAUSTIVE "Zwischenbelegung" fdc_resource_queue

# ── leere Ressourcendomaene (U > C) ist kein PASS ──────────────────────────
rumpf "$GUT"
modell "$(fest 5)" "$(fest 6)" "$(fest 0)"
pruefe "U > C" UNPROVEN - "keine zulaessige Belegung"

# ── bool-Modulvariable bleibt bei Ablehnung unveraendert ───────────────────
cat > g.lyx <<'LYX'
var used: u32 := 0;
var merker: bool := false;
fn nimm(capacity: u32, n: u32, k: u32): bool {
  if (used >= capacity) { if (n + n + n + n + n == k + 7000) { merker := true; } return false; }
  used := used + 1;
  return true;
}
fn main(): int64 { return 0; }
LYX
cat > m.fdc <<'FDC'
model merker version 1
symbol g.nimm
input capacity: u32
input n: u32
input k: u32
global used: u32
global merker: bool
resource platz state used capacity capacity take 0 put 1 accept result
FDC
pruefe "Merker bei Ablehnung gesetzt" UNPROVEN - "Ablehnung ohne Aenderung" fdc_resource_platz

# ── int64-Ueberlauf im Pruefer (4 * n = 2^64) ist nie ein FAIL ──────────────
printf 'var used: u64 := 0;\nfn gross(capacity: u64, n: u64): bool {\n  if (used > capacity) { return false; }\n  if (n > used / 4) { return false; }\n  if (used - 4 * n >= capacity) { return false; }\n  used := used - 4 * n;\n  used := used + 1;\n  return true;\n}\nfn main(): int64 { return 0; }\n' > g.lyx
printf 'model m version 1\nsymbol g.gross\ninput capacity: u64 [8 .. 8]\ninput n: u64 [0 .. 4611686018427387904]\nglobal used: u64 [0 .. 8]\nresource opstack state used capacity capacity take 4 * n put 1 accept result\n' > m.fdc
pruefe "Ueberlauf im Pruefer" PASS STATIC_PROOF ""

# ── Fehler der Beschreibung ────────────────────────────────────────────────
rumpf "$GUT"
fehler() {
  modell "" "" ""; sed -i "$2" m.fdc
  "$LYXC" --std-path="$ROOT" g.lyx -o g --fdc-model m.fdc > log 2>&1 && { no "$1" "rc 0"; return; }
  grep -qF -- "$3" log && ok || no "$1" "$(grep -m3 -E 'error|LYX' log)"
}
fehler "doppelte ID" 's/^resource .*/&\n&/' "doppelte Ressourcen-ID"
fehler "Stand ohne global" 's/state used/state n/' "state braucht eine vorher beschriebene global-Zeile"
fehler "unbekannte Modulvariable" 's/^global used/global benutzt/' "keine Modulvariable: benutzt"
fehler "Kapazitaet bool" 's/capacity capacity/capacity true/' "Ganzzahlausdruck erwartet"
fehler "blanker global in ensures" 's/^resource .*/&\nensures used == 0/' "Modulvariable in ensures nur als old"

rumpf "$GUT"
modell "" "" ""; sed -i 's/^input capacity: u32 *$/& unit words/; s/^global used: u32 *$/& unit bytes/' m.fdc
"$LYXC" --std-path="$ROOT" g.lyx -o g --fdc-model m.fdc > log 2>&1 && no "Einheit capacity" "rc 0" || { grep -qF 'LYX-FDC-006: Einheitenfehler' log && ok || no "Einheit capacity" "$(grep -m2 LYX log)"; }

# Modulvariable ohne global-Zeile: nie still uebergangen
cat > m.fdc <<'FDC'
model m version 1
symbol g.compare
input capacity: u32
input n: u32
ensures result == true
FDC
pruefe "ohne global-Zeile" UNSUPPORTED - "Name ohne Modellzeile" fdc_ensures_1

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
