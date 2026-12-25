#!/usr/bin/env bash
# tests/gc_daten_3673_test.sh -- #3673: --gc-functions entfernt unerreichbare
# Funktionen samt Daten; das Verhalten bleibt (Differenz gegen den vollen Build).
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAIL=0
cd "$TMP" || exit 1
ja() { echo "PASS $1"; }
nein() { echo "FAIL $1"; FAIL=1; }

cat > ud.lyx <<'LYX'
unit ud;
pub var tot: int64[2000];
pub var totText: pchar := "TOTE_VARIABLE_XYZ"c;
pub var lebt: int64 := 5;
var privLebt: int64[4];
fn zaehle(): int64 { var i: int64 := 0; while (i < 3) { i := i + 1; } PrintStr("INIT\n"c); return i; }
pub var mitWirkung: int64 := zaehle();
pub fn Schreibe(): int64 { PrintStr("TOTE_FUNKTION_XYZ"c); PrintStr(totText); tot[1] := 1; return sys_unlink("x"c); }
pub fn Lies(): int64 { privLebt[2] := lebt; return privLebt[2] + 1; }
LYX
printf 'import ud;\nfn main(): int64 { PrintInt(Lies()); PrintStr("\\n"c); return Lies(); }\n' > m.lyx
for n in voll gc; do
  f=""; [ $n = gc ] && f=--gc-functions
  timeout 120 "$LYXC" m.lyx -I . --std-path="$ROOT" $f --map-file -o $n > $n.log 2>&1 || nein "$n uebersetzt nicht: $(grep -m3 error $n.log)"
  timeout 10 ./$n > $n.aus 2>&1; echo "rc=$?" >> $n.aus
done
if cmp -s voll.aus gc.aus && grep -q '^rc=6' gc.aus && grep -q INIT gc.aus; then ja "gleiches Verhalten, Initialisierer mit Wirkung bleibt"; else nein "Verhalten: $(cat voll.aus) / $(cat gc.aus)"; fi
# Gegenprobe zuerst: im vollen Build ist beides da.
if grep -aq TOTE_FUNKTION_XYZ voll && grep -aq TOTE_VARIABLE_XYZ voll; then ja "voller Build enthaelt Funktion und Daten"; else nein "Gegenprobe: Marken fehlen im vollen Build"; fi
if ! grep -aq 'TOTE_' gc; then ja "gc: Zeichenketten der toten Funktion und Variable fehlen"; else nein "gc: tote Daten noch da"; fi
dat() { awk '$1==".data"{print $3; exit}' "$1.map"; }
if [ $(( $(dat voll) - $(dat gc) )) -ge 16000 ]; then ja "gc: Datenbereich um das tote Array kleiner ($(dat voll) -> $(dat gc))"; else nein "Datenbereich: $(dat voll) -> $(dat gc)"; fi

# Erreichbar heisst bleibt -- auch ein Aufruf, den eine Richtlinie verbieten wuerde.
printf 'import ud;\nfn main(): int64 { if (Lies() == 99) { return Schreibe(); } return 0; }\n' > e.lyx
timeout 120 "$LYXC" e.lyx -I . --std-path="$ROOT" --gc-functions -o e > e.log 2>&1 || nein "e uebersetzt nicht"
if grep -aq TOTE_FUNKTION_XYZ e && grep -aq TOTE_VARIABLE_XYZ e; then ja "erreichbare Funktion samt Daten bleibt"; else nein "erreichbare Funktion entfernt"; fi

# pool: der Codegen ruft alloc, ohne dass der Name im Quelltext steht.
printf 'import std.alloc;\ntype K = class { a: int64; };\nfn main(): int64 { var r: int64 := 0; pool { var k: K := new K(); k.a := 4; r := k.a; } return r; }\n' > p.lyx
if timeout 120 "$LYXC" p.lyx --std-path="$ROOT" --gc-functions -o p > p.log 2>&1; then
  timeout 10 ./p; rc=$?; [ $rc = 4 ] && ja "pool laeuft unter gc" || nein "pool: rc $rc"
else nein "pool: $(grep -m3 error p.log)"; fi

# Bibliothek (--emit=obj): pub-Variablen und -Funktionen sind von aussen sichtbar.
timeout 120 "$LYXC" m.lyx -I . --std-path="$ROOT" --emit=obj --gc-functions -o ud.o > o.log 2>&1
if grep -aq TOTE_VARIABLE_XYZ ud.o; then ja "Objekt behaelt oeffentliche Variablen"; else nein "Objekt: Variable fehlt: $(grep -m3 error o.log)"; fi
exit $FAIL
