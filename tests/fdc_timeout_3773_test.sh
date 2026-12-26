#!/usr/bin/env bash
# tests/fdc_timeout_3773_test.sh -- #3773: Timeout-Automat (T01-T05). Die
# Schrittfunktion wird per Breitensuche gegen Konzept 4.3 geprueft; jede
# Kernregel hat eine fehlerhafte Variante, und die Laeufe werden am
# uebersetzten Programm nachgemessen.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$TMP" || exit 1

cat > kopf.lyx <<'LYX'
var st: u8 := 0;      // 0 frei, 1 wartend, 2 gemeldet
var cur: u8 := 0;
var age: u8 := 0;
var lim: u8 := 1;
fn step(start: u8, reply: u8, limit: u8, tick: u8): u8 {
  if (start != 0) {
    if (st == 0) { st := 1; cur := start; age := 0; }
    return 0;
  }
  if (st != 0 && reply == cur) { st := 0; age := 0; }
  if (limit >= 1 && limit <= 8) { lim := limit; }
  if (tick != 0 && st == 1) {
    if (age < 8) { age := age + 1; }
    if (age >= lim) { st := 2; return cur; }
  }
  return 0;
}
LYX
printf 'fn main(): int64 { return 0; }\n' | cat kopf.lyx - > gut.lyx
modell() {  # <Zusatz am global lim> <Zeile budget oder leer>
  cat > m.fdc <<FDC
model watchdog version 1
symbol g.step
input start: u8
input reply: u8
input limit: u8
input tick: u8
global st: u8 [0 .. 2]
global cur: u8 [0 .. 3]
global age: u8 [0 .. 8]
global lim: u8 [1 .. 8] $1
timeout wd open start reply reply limit limit tick tick bound lim
$2
FDC
}
# pruefe <name> <Status> <Art> <Text|""> [sed-Ausdruck am Rumpf]
pruefe() {
  if [ -n "${5:-}" ]; then sed "$5" gut.lyx > g.lyx; cmp -s g.lyx gut.lyx && { no "$1" "Mutant wirkungslos"; return; }
  else cp gut.lyx g.lyx; fi
  rm -f r.json
  timeout 600 "$LYXC" --std-path="$ROOT" g.lyx -o g --fdc-model m.fdc --evidence-report r.json > log 2>&1 \
    || { no "$1" "rc $? $(grep -m3 -E 'error|LYX' log)"; return; }
  got="$(python3 -c 'import json
for p in json.load(open("r.json"))["obligations"]:
    if p["id"].endswith("/fdc_timeout_wd"): print(p["status"], p["evidence_kind"] or "-")')"
  [ "$got" = "$2 $3" ] || { no "$1" "erwartet $2 $3, ist $got: $(grep -m3 timeout log)"; return; }
  [ -z "$4" ] || grep -qF -- "$4" log || { no "$1" "Meldung '$4' fehlt: $(grep -m3 timeout log)"; return; }
  ok
}

modell "" ""
pruefe "korrekt" PASS EXHAUSTIVE ""
grep -qF 'keine Echtzeitzusage' r.json && grep -qF '8 Takte' r.json && ok || no "T05 Annahme" "fehlt"
grep -qF 'Zustaende 416' r.json && ok || no "Zustandszahl" "$(grep -m1 -o 'Zustaende [0-9]*' r.json)"

# ── Jede Kernregel: die fehlerhafte Variante wird erkannt ──────────────────
pruefe "Gleichheit statt >=" FAIL TESTED "kuerzeste Folge: Grenze" 's/age >= lim/age == lim/'
pruefe "ohne Auslösesperre" FAIL TESTED "erwartet 0, beobachtet" 's/tick != 0 \&\& st == 1/tick != 0 \&\& st != 0/'
pruefe "Sperre bleibt nach Antwort" FAIL TESTED "kuerzeste Folge" 's/reply == cur) { st := 0; age := 0; }/reply == cur \&\& st == 1) { st := 0; age := 0; }/'
pruefe "Vergleich vor Erhoehung" FAIL TESTED "erwartet 1, beobachtet 0" 's/^    if (age < 8) { age := age + 1; }$//;s/^    if (age >= lim) { st := 2; return cur; }$/    if (age >= lim) { st := 2; return cur; }\n    if (age < 8) { age := age + 1; }/'
pruefe "Takt vor Grenzwechsel" FAIL TESTED "grenze" 's/^  if (limit >= 1 \&\& limit <= 8) { lim := limit; }$//;s/^  return 0;\n}/X/;s/^    if (age >= lim) { st := 2; return cur; }$/    if (age >= lim) { st := 2; if (limit >= 1 \&\& limit <= 8) { lim := limit; } return cur; }\n  }\n  if (limit >= 1 \&\& limit <= 8) { lim := limit; }\n  if (tick == 99) {/'
pruefe "fremde ID beendet" FAIL TESTED "antwort" 's/reply == cur/reply != 0/'
pruefe "Doppelstart setzt Alter" FAIL TESTED "start" 's/if (st == 0) { st := 1; cur := start; age := 0; }/if (st == 0) { st := 1; cur := start; } age := 0;/'
pruefe "ungueltige Grenze gekappt" FAIL TESTED "grenze 9" 's/^  if (limit >= 1 \&\& limit <= 8) { lim := limit; }$/&\n  if (limit > 8) { lim := 1; }/'
pruefe "ungueltige Grenze uebernommen" UNPROVEN - "Wert 9" 's/limit <= 8/limit <= 9/'
pruefe "Antwort nach dem Takt" FAIL TESTED "antwort" 's/^  if (st != 0 \&\& reply == cur) { st := 0; age := 0; }$//;s/^    if (age >= lim) { st := 2; return cur; }$/    if (age >= lim) { st := 2; if (reply == cur) { st := 0; } return cur; }\n  }\n  if (st != 0 \&\& reply == cur) { st := 0; age := 0; }\n  if (tick == 99) {/'

# Startwert der Grenze ausserhalb des Bereichs: diesen Zustand sieht die Suche nie.
modell "" ""
pruefe "Startwert der Grenze ausserhalb" UNPROVEN - "Startwert im Quelltext" 's/^var lim: u8 := 1;/var lim: u8 := 0;/'
# Ungueltige Grenze UNTER dem Bereich [2 .. 8] und der groesste Wert des Typs.
modell "" ""
sed -i 's/^global lim: u8 \[1 .. 8\]/global lim: u8 [2 .. 8]/' m.fdc
sed 's/limit >= 1 \&\& limit <= 8/limit >= 2 \&\& limit <= 8/;s/^var lim: u8 := 1;/var lim: u8 := 2;/' gut.lyx > zwei.lyx
cp gut.lyx gut.orig; cp zwei.lyx gut.lyx
pruefe "Bereich 2..8 korrekt" PASS EXHAUSTIVE ""
pruefe "Grenze unter dem Bereich" FAIL TESTED "grenze 1" 's/^  if (limit >= 2 \&\& limit <= 8) { lim := limit; }$/&\n  if (limit == 1) { lim := 2; }/'
pruefe "groesster Typwert" FAIL TESTED "grenze 255" 's/^  if (limit >= 2 \&\& limit <= 8) { lim := limit; }$/&\n  if (limit == 255) { lim := 2; }/'
cp gut.orig gut.lyx

# ── Offene Nachweise sind nie PASS ─────────────────────────────────────────
modell "" "budget 20"
pruefe "Budget erschoepft" UNPROVEN - "Zustandsbudget erschoepft"
modell "unit ms" ""
pruefe "T05 Echtzeiteinheit" UNPROVEN - "nichts ueber Echtzeit"
modell "" ""
sed -i 's/^global age: u8 \[0 .. 8\]/global age: u8 [0 .. 7]/' m.fdc
pruefe "Bereich verlassen" UNPROVEN - "verlaesst den deklarierten Bereich"
modell "" ""
pruefe "Startwert abweichend" UNPROVEN - "Startwert im Quelltext" 's/^var age: u8 := 0;/var age: u8 := 3;/'
pruefe "Schleife im Rumpf" UNSUPPORTED - "nicht unterstuetzt" 's/^  return 0;$/  while (tick > 1) { }\n  return 0;/'
modell "" ""
sed -i 's/^global lim: u8 \[1 .. 8\]/global lim: u8 [0 .. 8]/' m.fdc
cp gut.lyx g.lyx; "$LYXC" --std-path="$ROOT" g.lyx -o g --fdc-model m.fdc > log 2>&1 && no "Grenze 0" "rc 0" || { grep -qF 'bound braucht einen Bereich' log && ok || no "Grenze 0" "$(grep -m2 LYX log)"; }

# ── T01-T04 am uebersetzten Programm ───────────────────────────────────────
cat > szen.lyx <<'LYX'
import std.io;
var zaehler: int64 := 0;
fn takte(n: int64) {
  var i: int64 := 0;
  while (i < n) {
    zaehler := zaehler + 1;
    var a: u8 := step(0, 0, 0, 1);
    if (a != 0) { PrintLn(StrConcat("alarm ", StrConcat(IntToStr(a as int64), StrConcat(" takt ", IntToStr(zaehler))))); }
    i := i + 1;
  }
}
fn main(): int64 {
  var x: u8 := step(0, 0, 8, 0);
  x := step(1, 0, 0, 0); takte(5); x := step(0, 0, 3, 0); takte(4);       // T01, T02
  x := step(0, 0, 1, 0); takte(2);                                         // T02: erneutes Senken
  x := step(0, 1, 0, 0); x := step(0, 0, 4, 0); zaehler := 0;
  x := step(2, 0, 0, 0); takte(2); x := step(0, 2, 0, 0);                  // T03: Antwort vor Faelligkeit
  x := step(1, 0, 0, 0); takte(2); x := step(0, 2, 0, 0); x := step(3, 0, 0, 0); takte(3);  // T04
  return 0;
}
LYX
cat kopf.lyx szen.lyx > s0.lyx; sed -i '/^import std.io;$/d' s0.lyx; sed -i '1i import std.io;' s0.lyx
"$LYXC" --std-path="$ROOT" s0.lyx -o s0 > log 2>&1 && ist="$(./s0 | tr '\n' ';')" || ist="Bau: $(tail -2 log)"
soll="alarm 1 takt 6;alarm 1 takt 6;"
[ "$ist" = "$soll" ] && ok || no "T01-T04" "erwartet '$soll', ist '$ist'"
sed 's/age >= lim/age == lim/' s0.lyx > s1.lyx
"$LYXC" --std-path="$ROOT" s1.lyx -o s1 > log 2>&1 && ist="$(./s1 | tr '\n' ';')" || ist="Bau"
[ "$ist" != "$soll" ] && ok || no "T01 Gleichheit am Programm" "bleibt gleich"

# ── Die 288 Zeitfaelle aus #3766 am uebersetzten Programm ──────────────────
"$LYXC" "$ROOT/tools/fdc_referenz.lyx" --std-path="$ROOT" -o ref > log 2>&1 && ./ref --fixtures > v.jsonl || { no "Vektoren" "$(tail -2 log)"; }
grep '"model":"timeout/0.1"' v.jsonl > t.jsonl
awk 'function zahl(k,  s){s=$0; sub(".*\"" k "\":","",s); return s+0}
  { id=$0; sub(".*\"id\":\"","",id); sub("\".*","",id); printf "  fall(\"%s\", %d, %d, %d);\n", id, zahl("old"), zahl("elapsed"), zahl("new") }' t.jsonl > faelle.txt
{ echo 'import std.io;'; cat kopf.lyx; cat <<'LYX'
fn fall(id: pchar, alt: int64, vergangen: int64, neu: int64) {
  st := 0; cur := 0; age := 0; lim := 1;
  var x: u8 := step(0, 0, alt as u8, 0);
  x := step(1, 0, 0, 0);
  var t: int64 := 0;
  var liste: pchar := "";
  while (t < 8) {
    var g: u8 := 0;
    if (t == vergangen) { g := neu as u8; }
    t := t + 1;
    if (step(0, 0, g, 1) != 0) {
      if (StrLen(liste) > 0) { liste := StrConcat(liste, ","); }
      liste := StrConcat(liste, IntToStr(t));
    }
  }
  PrintLn(StrConcat("{\"id\":\"", StrConcat(id, StrConcat("\",\"result\":{\"alarm_ticks\":[", StrConcat(liste, "]}}")))));
}
fn main(): int64 {
LYX
cat faelle.txt; printf '  return 0;\n}\n'; } > v.lyx
"$LYXC" --std-path="$ROOT" v.lyx -o vl > log 2>&1 && ./vl > erg.jsonl || no "288 Bau" "$(tail -3 log)"
"$ROOT/tools/fdc_treiber.sh" t.jsonl cat erg.jsonl > l.log 2>&1 && ok || no "288 Faelle" "$(tail -3 l.log)"

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
