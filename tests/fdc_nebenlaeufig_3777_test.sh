#!/usr/bin/env bash
# tests/fdc_nebenlaeufig_3777_test.sh -- #3777: Nebenlaeufigkeit und
# Ereignisbilanz (C01-C03). Je Kernregel eine fehlerhafte und eine korrigierte
# Variante; Status UND Nachweisart aus dem Bericht.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$TMP" || exit 1

# prog <Globale> <post> <take> [main-Rumpf] [weiteres]
prog() {
  printf '%s\nfn post() {\n%s\n}\nfn take(): int64 {\n%s\n}\n%s\nfn main(): int64 {\n%s\n  return 0;\n}\n' \
    "$1" "$2" "$3" "${5:-}" "${4:-  post(); var r: int64 := take();}" > g.lyx
}
# modell <events-Zeile> [Kontextzeilen]
modell() {
  printf 'model m version 1\nsymbol g.post\n%s\n%s\n' \
    "${2:-$(printf 'task post\ntask take')}" "$1" > m.fdc
}
status() { # <Verpflichtung>
  python3 -c 'import json,sys
for p in json.load(open("r.json"))["obligations"]:
    if p["id"].endswith("/"+sys.argv[1]): print(p["status"], p["evidence_kind"] or "-")' "$1"
}
# pruefe <name> <Verpflichtung> <Status> <Art> [Text]
pruefe() {
  rm -f r.json
  timeout 60 "$LYXC" --std-path="$ROOT" g.lyx -o g --fdc-model m.fdc --evidence-report r.json > log 2>&1 \
    || { no "$1" "rc $? $(grep -m3 -E 'error|LYX' log)"; return; }
  got="$(status "$2")"
  [ "$got" = "$3 $4" ] || { no "$1" "erwartet $3 $4, ist '$got': $(grep -m3 LYX log)"; return; }
  [ -z "${5:-}" ] || grep -qF -- "$5" log || { no "$1" "Meldung '$5' fehlt: $(grep -m3 LYX log)"; return; }
  ok
}
P() { pruefe "$1" fdc_events_e "$2" "$3" "${4:-}"; }
K() { pruefe "$1" fdc_concurrency "$2" "$3" "${4:-}"; }

# ── C01: atomarer Bool (int64 0/1), zwei Ereignisse vor Abholung ───────────
FLAG='var flag: int64 := 0;'
SETZ='  var a: int64 := atomic_store(@flag, 1);'
NIMM='  return atomic_store(@flag, 0);'
prog "$FLAG" "$SETZ" "$NIMM"
modell 'events e count state flag producer post consumer take'
P "C01 Zaehlpflicht mit Flag" FAIL EXHAUSTIVE "ausstehend=1 ergibt ausstehend=1"
grep -qF 'Folge ab Start: 2 x erzeugen' log && ok || no "C01 Folge" "fehlt"
K "C01 Flag ist synchronisiert" PASS STATIC_PROOF
modell 'events e coalesce state flag producer post consumer take'
P "C01 Zusammenfassung zulaessig" PASS STATIC_PROOF
# Laden und Loeschen getrennt: ein Ereignis dazwischen geht verloren.
prog "$FLAG" "$SETZ" '  var v: int64 := atomic_load(@flag);
  var b: int64 := atomic_store(@flag, 0);
  return v;'
P "C01 Abholen in zwei Schritten" UNPROVEN - "kein unteilbarer Schritt"
prog "$FLAG" "$SETZ" '  return atomic_load(@flag);'
P "C01 Abholen ohne Loeschen" FAIL EXHAUSTIVE "abholen"
# Korrigiert fuer die Zaehlpflicht: Zaehler unter Sperre, explizite Ablehnung.
ZG='var sperre: int64 := 0;
var offen: int64 := 0;
var weg: int64 := 0;'
L='  while (atomic_cas(@sperre, 0, 1) != 0) { cpu_pause(); }'
U='  var u: int64 := atomic_store(@sperre, 0);'
POST="$L
  if (offen >= 8) { weg := weg + 1; } else { offen := offen + 1; }
$U"
TAKE="$L
  var n: int64 := offen;
  offen := 0;
$U
  return n;"
ZEV='events e count state offen producer post consumer take rejected weg capacity 8 lock sperre'
prog "$ZG" "$POST" "$TAKE"
modell "$ZEV"
P "C01 Zaehler unter Sperre" PASS STATIC_PROOF
K "C01 Zaehler synchronisiert" PASS STATIC_PROOF

# ── C03: Zaehler erschoepft / Queue voll ───────────────────────────────────
prog "$ZG" "$L
  offen := offen + 1;
$U" "$TAKE"
P "C03 Queue ohne Vollpruefung" FAIL EXHAUSTIVE "still verloren oder ueberschrieben"
prog "$ZG" "$L
  if (offen > 8) { weg := weg + 1; } else { offen := offen + 1; }
$U" "$TAKE"
P "C03 Grenze um eins verschoben" FAIL EXHAUSTIVE "ausstehend=8"
prog "$ZG" "$L
  if (offen < 8) { offen := offen + 1; }
$U" "$TAKE"
P "C03 stilles Verwerfen" FAIL EXHAUSTIVE "still verloren"
prog "$ZG" "$POST" "$TAKE"
modell "$ZEV strict"
P "C03 Verlustverbot ohne Lastgrenze" UNPROVEN - "Lastgrenze"
modell "${ZEV/count/ordered}"
P "C03 Reihenfolge und Inhalt nicht geprueft" UNPROVEN - "Nutzdatenpublikation"
prog "$ZG" "$L
  offen := offen + 1;
$U" "$TAKE"
P "C03 ordered ohne Vollpruefung" FAIL EXHAUSTIVE
# schmaler Zaehler: Umbruch bei 255
prog 'var sperre: int64 := 0;
var offen: u8 := 0;' "$L
  offen := offen + 1;
$U" "$L
  var n: int64 := offen as int64;
  offen := 0;
$U
  return n;"
modell 'events e count state offen producer post consumer take lock sperre'
P "C03 u8-Zaehler laeuft um" FAIL EXHAUSTIVE "ausstehend=255 ergibt ausstehend=0"
# int64 ohne Grenze: nur am Typende falsch -> offene Lastgrenze, nie PASS
prog 'var c: int64 := 0;' '  var a: int64 := atomic_fetch_add(@c, 1);' '  return atomic_store(@c, 0);'
modell 'events e count state c producer post consumer take'
P "C03 unbegrenzte Last" UNPROVEN - "Lastgrenze"
# CAS-Schleife ist ein lockfreier Algorithmus
prog 'var c: int64 := 0;' '  while (true) {
    var v: int64 := atomic_load(@c);
    if (atomic_cas(@c, v, v + 1) == v) { return; }
  }' '  return atomic_store(@c, 0);'
P "lockfreie CAS-Schleife" UNPROVEN - "lockfreier"

# ── C02: Task / Interrupt ──────────────────────────────────────────────────
IRQ="$(printf 'task take\ninterrupt post')"
prog "$FLAG" '  flag := 1;' '  var v: int64 := flag;
  flag := 0;
  return v;'
modell 'events e coalesce state flag producer post consumer take' "$IRQ"
K "C02 ohne Synchronisation" FAIL EXHAUSTIVE "Konflikt auf flag: task take greift in take"
grep -qF 'x86-64: atomic_* seq_cst' log && ok || no "C02 Speichermodell" "nicht benannt"
prog "$FLAG" "$SETZ" "$NIMM"
K "C02 atomar" PASS STATIC_PROOF
prog "$FLAG" "$SETZ" '  var v: int64 := flag;
  var b: int64 := atomic_store(@flag, 0);
  return v;'
K "C02 nur eine Seite atomar" FAIL EXHAUSTIVE "task take greift in take"
# Sperre: zwischen Tasks gueltig, mit Interrupt nie
prog "$ZG" "$POST" "$TAKE"
modell "$ZEV" "$IRQ"
K "C02 Spinlock im Interrupt" UNPROVEN - "verklemmen"
P "C02 Bilanz haengt an der Synchronisation" UNPROVEN - "Nebenlaeufigkeit nicht belegt"
# Konflikt nur ueber einen Helfer erreichbar
prog "$FLAG" '  hilf();' "$NIMM" '  post(); var r: int64 := take();' 'fn hilf() { flag := 1; }'
modell 'events e coalesce state flag producer post consumer take' "$IRQ"
K "C02 Konflikt ueber Helfer" FAIL EXHAUSTIVE "greift in hilf"
# nicht deklarierter Thread-Einstieg greift zu
prog "$FLAG" "$SETZ" "$NIMM" '  post(); var r: int64 := take(); drittes();' 'fn drittes() { flag := 0; }'
K "C02 Zugriff ausserhalb der Kontexte" UNPROVEN - "ausserhalb der deklarierten Kontexte"
# unbekannter Aufruf ist nicht nebenwirkungsfrei
prog "$FLAG" "$SETZ
  poke64(4096, 1);" "$NIMM"
K "unbekannter Aufruf" UNPROVEN - "nicht als nebenwirkungsfrei"
prog "$FLAG" "$SETZ
  fremd();" "$NIMM" '' '@cap(system.exit)
extern fn fremd() link "libc.so.6";'
K "extern-Aufruf" UNPROVEN -
prog "$FLAG" '  var p: int64 := @flag;' "$NIMM"
K "Alias" UNPROVEN - "Alias"
prog 'pub var flag: int64 := 0;' "$SETZ" "$NIMM"
K "pub-Variable" UNPROVEN - "pub-Variable"
prog 'var flag: bool := false;' '  var a: int64 := atomic_store(@flag, 1);' "$NIMM"
K "atomar auf bool" UNPROVEN - "64-Bit"
prog "$FLAG" "$SETZ" "$NIMM"
modell 'events e coalesce state flag producer post consumer take' "$(printf 'task post\ntask take\ndma ring')"
K "unbekanntes DMA" UNPROVEN - "DMA"
P "DMA sperrt die Bilanz" UNPROVEN -
printf 'model m version 1\nsymbol g.post\nevents e coalesce state flag producer post consumer take\n' > m.fdc
K "ohne Kontextzeile" UNPROVEN - "keine task- oder interrupt-Zeile"

# Sperrdisziplin, fremde Schreiber, Rechnung mit Konstanten
prog "$ZG" "$L
$U
  offen := offen + 1;" "$TAKE"
modell "$ZEV"
P "Zugriff nach der Freigabe" UNPROVEN - "ohne die Sperre"
prog "$ZG" "$POST" "$TAKE" '  post(); var r: int64 := take(); frei();' 'fn frei() { var u: int64 := atomic_store(@sperre, 0); }'
modell "$ZEV" "$(printf 'task post\ntask take\ntask frei')"
K "Freigabe durch Dritte" UNPROVEN - "nicht gehaltenen Sperre"
prog "$FLAG" "$SETZ" "$NIMM" '  post(); var r: int64 := take(); leer();' 'fn leer() { var a: int64 := atomic_store(@flag, 0); }'
modell 'events e coalesce state flag producer post consumer take' "$(printf 'task post\ntask take\ntask leer')"
P "dritter Schreiber" UNPROVEN - "auch hier beschrieben: leer"
prog "$ZG" "$L
  if (offen >= 500 + 500) { weg := weg + 1; } else { offen := offen + 1; }
$U" "$TAKE"
modell "$ZEV"
P "Konstantenrechnung ausserhalb der Stichproben" UNPROVEN - "um +1 oder -1"

# ── Gegenlese: falsche PASS ────────────────────────────────────────────────
prog "$ZG" "$L
  var i: int64 := 0;
  while (i < 2) {
    offen := offen + 1;
$U
    i := i + 1;
  }" "$TAKE"
modell "$ZEV"
K "Freigabe in der Schleife" UNPROVEN - "Schleife"
ZEV100='events e count state offen producer post consumer take rejected weg capacity 100 lock sperre'
prog "$ZG" "$L
  if (offen == (300 as u8) as int64) {
$U
    return;
  }
  if (offen >= 100) { weg := weg + 1; } else { offen := offen + 1; }
$U" "$TAKE"
modell "$ZEV100"
P "gekuerzte Konstante" UNPROVEN - "gekuerzt"
prog "$ZG" "$POST" "$TAKE"
sed -i -e 's/^fn post() {/con grenze: int64 := 8;\nfn post(grenze: int64) {/' -e 's/  post(); var r/  post(1); var r/' g.lyx
modell "$ZEV"
sed -i "s/^symbol g.post/symbol g.post\ninput grenze: int64/" m.fdc
P "producer mit Parameter" UNPROVEN - "ohne Parameter"
prog "$ZG" "$L
  var a: int64 := atomic_fetch_add(@offen, 1);
$U" "$L
  var n: int64 := atomic_store(@offen, 0);
$U
  return n;"
modell 'events e count state offen producer post consumer take lock sperre' "$IRQ"
K "Spinlock im Interrupt trotz atomarem Stand" UNPROVEN - "verklemmen"
# ── Gegenlese: falsche FAIL ────────────────────────────────────────────────
prog "$ZG" "$L
  hilf();
$U" "$TAKE" '  post(); var r: int64 := take();' 'fn hilf() { if (offen >= 8) { weg := weg + 1; } else { offen := offen + 1; } }'
modell "$ZEV"
K "Helfer unter der Sperre" UNPROVEN - "Helfer"
prog "$FLAG" '  if (flag == 0) { var a: int64 := atomic_store(@flag, 1); }' '  return atomic_load(@flag);'
modell 'events e coalesce state flag producer post consumer take'
K "gewoehnliches Lesen des einzigen Schreibers" PASS STATIC_PROOF
# ── Bestand je Ressource im Bericht ────────────────────────────────────────
prog "$FLAG" "$SETZ" "$NIMM"
modell 'events e coalesce state flag producer post consumer take' "$IRQ"
K "atomar mit Interrupt" PASS STATIC_PROOF
grep -qF 'flag: Leser task take, interrupt post; Schreiber task take, interrupt post; Synchronisation atomar; DMA keine' r.json && ok || no "Bestand je Ressource" "$(grep -m1 -o 'flag: Leser[^"]*' r.json)"

# echter Thread: Einstieg als Wert uebergeben, die Huelle bleibt bekannt
printf 'import std.thread;\n%s\nfn post(a: int64): int64 {\n%s\n  return 0;\n}\nfn take(): int64 {\n%s\n}\nfn main(): int64 { var t: Thread := ThreadCreate(post as int64, 0); ThreadJoin(t); var r: int64 := take(); return 0; }\n' "$FLAG" "$SETZ" "$NIMM" > g.lyx
printf 'model m version 1\nsymbol g.take\ntask post\ntask take\n' > m.fdc
K "std.thread Einstieg" PASS STATIC_PROOF

# ── Speicherordnung am Erzeugnis, Lauf, anderes Ziel ───────────────────────
printf 'import std.io;\n%s\nfn post() {\n%s\n}\nfn take(): int64 {\n%s\n}\nfn main(): int64 { post(); post(); PrintLn(IntToStr(take())); return 0; }\n' "$FLAG" "$SETZ" "$NIMM" > l.lyx
timeout 60 "$LYXC" --std-path="$ROOT" l.lyx -o l > log 2>&1 && ist="$(timeout 10 ./l)" || ist="Bau"
[ "$ist" = 1 ] && ok || no "Lauf Flag" "zwei Ereignisse, gemeldet $ist"
python3 -c 'import sys; sys.exit(0 if b"\x48\x87\x07" in open("l","rb").read() else 1)' && ok || no "xchg" "fehlt im Erzeugnis"
printf 'import std.io;\n%s\nfn post() {\n%s\n}\nfn take(): int64 {\n%s\n}\nfn main(): int64 { var i: int64 := 0; while (i < 10) { post(); i := i + 1; } PrintLn(IntToStr(weg)); PrintLn(IntToStr(take())); return 0; }\n' "$ZG" "$POST" "$TAKE" > l.lyx
timeout 60 "$LYXC" --std-path="$ROOT" l.lyx -o l > log 2>&1 && ist="$(timeout 10 ./l | tr '\n' ' ')" || ist="Bau"
[ "$ist" = "2 8 " ] && ok || no "Lauf Queue voll" "10 Ereignisse, abgelehnt/verarbeitet '$ist'"
prog "$FLAG" "$SETZ" "$NIMM"
modell 'events e coalesce state flag producer post consumer take'
rm -f r.json
timeout 60 "$LYXC" --std-path="$ROOT" --target=arm64 g.lyx -o g --fdc-model m.fdc --evidence-report r.json > log 2>&1
[ "$(status fdc_events_e)" = "UNSUPPORTED -" ] && ok || no "arm64" "'$(status fdc_events_e)' $(grep -m3 -E 'error|LYX' log)"
# ohne --evidence-report laeuft die Pruefung trotzdem
modell 'events e count state flag producer post consumer take'
timeout 60 "$LYXC" --std-path="$ROOT" g.lyx -o g --fdc-model m.fdc > log 2>&1
grep -q 'LYX-FDC-007: g.post/fdc_events_e' log && ok || no "ohne Bericht" "$(head -3 log)"
# Eingabefehler
modell 'events e zaehlen state flag producer post consumer take'
timeout 60 "$LYXC" --std-path="$ROOT" g.lyx -o g --fdc-model m.fdc > log 2>&1 && no "unbekannter Vertrag" "rc 0" || ok

echo "fdc_nebenlaeufig_3777: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
