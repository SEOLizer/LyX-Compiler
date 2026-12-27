#!/usr/bin/env bash
# tests/fdc_guard_3770_test.sh -- #3770: Schutzbedingungen. Maschinensemantik des
# Rumpfs gegen die mathematische Relation in `ensures` (G01-G03, B01, B02).

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }
cd "$TMP" || exit 1

# pruefe <name> <Status> <Art> <Text im Protokoll|""> -- g.lyx + m.fdc
pruefe() {
  rm -f r.json
  timeout 300 "$LYXC" --std-path="$ROOT" g.lyx -o g --fdc-model m.fdc --evidence-report r.json > log 2>&1 \
    || { no "$1" "rc $? $(grep -m3 -E 'error|LYX' log)"; return; }
  got="$(python3 -c 'import json
for p in json.load(open("r.json"))["obligations"]:
    if p["id"].endswith("/fdc_ensures_1"): print(p["status"], p["evidence_kind"] or "-")')"
  [ "$got" = "$2 $3" ] || { no "$1" "erwartet $2 $3, ist $got: $(grep -m3 ensures log)"; return; }
  [ -z "$4" ] || grep -qF -- "$4" log || { no "$1" "Meldung '$4' fehlt: $(grep -m3 ensures log)"; return; }
  ok
}
# modell <fn> <ensures> <name:typ:bereich>...   (bereich leer = ganzer Typ)
modell() {
  { printf 'model m version 1\nsymbol g.%s\n' "$1"; local e="$2"; shift 2
    for p in "$@"; do IFS=: read -r n t b <<< "$p"; printf 'input %s: %s %s\n' "$n" "$t" "$b"; done
    printf 'ensures %s\n' "$e"; } > m.fdc
}
rumpf() { printf '%s\nfn main(): int64 { return 0; }\n' "$1" > g.lyx; }

SOLL='result == (math(need) + math(i) + math(t) <= math(c))'
# ── G01: C=506, Eingabe=506, Zeitfeld=11, ungeprueter u32-Abzug ─────────────
rumpf 'fn zeit(c: u32, i: u32, t: u32, need: u32): bool { var rest: u32 := c - i - t; return need <= rest; }'
modell zeit "$SOLL" 'c:u32:[506 .. 506]' 'i:u32:[506 .. 506]' 't:u32:[11 .. 11]' 'need:u32:[0 .. 0]'
pruefe "G01 FAIL" FAIL EXHAUSTIVE "4294967285"
grep -qF 'Zeuge c=506 i=506 t=11 need=0' r.json && ok || no "G01 Zeuge im Bericht" "fehlt"
# gleiche Funktion ueber den vollen Bereich: Zeuge an den Grenzen
modell zeit "$SOLL" c:u32: i:u32: t:u32: need:u32:
pruefe "G01 voller Bereich" FAIL TESTED "Zwischenwert rest ="

# ── G02: erst Belegung pruefen, dann Restkapazitaet ohne Ueberlauf ──────────
GUT='fn gut(c: u32, i: u32, t: u32, need: u32): bool { if (i > c) { return false; } if (t > c - i) { return false; } return need <= c - i - t; }'
rumpf "$GUT"
modell gut "$SOLL" 'c:u32:[0 .. 15]' 'i:u32:[0 .. 15]' 't:u32:[0 .. 15]' 'need:u32:[0 .. 15]'
pruefe "G02 ganze Testdomaene" PASS EXHAUSTIVE ""
modell gut "$SOLL" c:u32: i:u32: t:u32: need:u32:
pruefe "G02 voller u32-Bereich" PASS STATIC_PROOF ""
rumpf "${GUT/t > c - i/t >= c - i}"
pruefe "G02 Grenze um eins verschoben" FAIL TESTED "Nachbedingung verletzt"
rumpf "${GUT/if (i > c) \{ return false; \} /}"
pruefe "G02 ohne Belegungspruefung" FAIL TESTED "Nachbedingung verletzt"

# u64 ohne Bereich: die Beziehung used <= capacity traegt den Beweis
U='result == (math(used) + math(required) <= math(capacity))'
rumpf 'fn fits(capacity: u64, used: u64, required: u64): bool { if (used > capacity) { return false; } return required <= capacity - used; }'
modell fits "$U" capacity:u64: used:u64: required:u64:
pruefe "u64 mit Guard" PASS STATIC_PROOF ""
rumpf 'fn fits(capacity: u64, used: u64, required: u64): bool { return required <= capacity - used; }'
pruefe "u64 ohne Guard" FAIL TESTED "Zeuge"
sed -i 's/^ensures/assume used <= capacity owner "a" source "b"\nensures/' m.fdc
pruefe "u64 mit Annahme statt Guard" PASS STATIC_PROOF ""
rumpf 'fn fits(capacity: u64, used: u64, required: u64): bool { if (used > capacity) { return false; } return used + required <= capacity; }'
pruefe "u64 Summe laeuft um" UNPROVEN - "Wertebereich"

# ── Differenzprobe: Auswerter == uebersetztes Programm (G03) ───────────────
# Je Fall: Funktion mit zwei Eingaben, feste Werte. Der Lauf nennt das
# Ergebnis; `ensures result == <Ergebnis>` muss halten, das Gegenteil nicht.
nr=0
diff_fall() { # <ta> <a> <tb> <b> <ret> <rumpf>
  nr=$((nr+1))
  local f="fn f(a: $1, b: $3): $5 { $6 }"
  local aus='return f('$2', '$4') as int64;'
  printf 'import std.io;\n%s\nfn main(): int64 { PrintLn(IntToStr(f(%s, %s) as int64)); return 0; }\n' "$f" "$2" "$4" > d.lyx
  "$LYXC" --std-path="$ROOT" d.lyx -o d > log 2>&1 || { no "diff $nr" "$(grep -m2 error log)"; return; }
  local ist; ist="$(./d)"
  local soll="result == $ist" gegen="result != $ist"
  if [ "$5" = bool ]; then
    if [ "$ist" = 1 ]; then soll="result == true"; gegen="result == false"; else soll="result == false"; gegen="result == true"; fi
  fi
  # ein u64 mit Bit 63 ist riesig, der Lauf druckt es als negative int64
  if [ "$5" = u64 ] && [ "${ist#-}" != "$ist" ]; then soll="result > 9223372036854775807"; gegen="result <= 9223372036854775807"; fi
  printf '%s\nfn main(): int64 { return 0; }\n' "$f" > g.lyx
  modell f "$soll" "a:$1:[$2 .. $2]" "b:$3:[$4 .. $4]"
  pruefe "diff $nr $6 => $ist" PASS EXHAUSTIVE ""
  modell f "$gegen" "a:$1:[$2 .. $2]" "b:$3:[$4 .. $4]"
  pruefe "diff $nr Gegenprobe $6" FAIL EXHAUSTIVE ""
}
diff_fall u32 0 u32 1 bool 'return a - b < 100;'
diff_fall u32 0 u32 1 bool 'var d: u32 := a - b; return d < 100;'
diff_fall u32 0 u32 1 bool 'return a - b < (100 as u32);'
diff_fall u64 0 u64 1 bool 'return a - b < 100;'
diff_fall u64 0 u64 1 bool 'return a - b < a;'
diff_fall u32 0 u32 5 bool 'return a - 1 > b;'
diff_fall u8 200 u8 100 bool 'return a + b > 255;'
diff_fall i8 100 i8 100 bool 'return a + b > 127;'
diff_fall u8 200 u8 100 u8 'return a + b;'
diff_fall u8 200 u8 100 u64 'var x: u8 := a + b; return x;'
diff_fall i8 100 i8 100 i64 'var x: i8 := a + b; return x;'
diff_fall u32 506 u32 11 u64 'var r: u32 := a - a - b; return r;'
diff_fall u32 506 u32 11 u64 'return (a - a - b) as u64;'
diff_fall u64 261 u64 0 bool 'return (a as u8) < 10;'
diff_fall i64 -7 i64 2 i64 'return a / b;'
diff_fall i64 -7 i64 2 i64 'return a % b;'
diff_fall u64 9 u64 2 u64 'return (a - 10) / b;'
diff_fall u64 9 u64 2 u64 'var x: u64 := a - 10; return x / b;'
diff_fall i64 -1 u64 5 bool 'return a < b;'
diff_fall u64 0 u64 0 bool 'var m: u64 := 18446744073709551615; var n: u64 := m + 1; return n == a;'
diff_fall u64 0 u64 0 bool 'return 18446744073709551615 + 1 == a;'
diff_fall u64 1 u64 0 bool 'var x: u32 := 4294967295; x := x + a; return x == b;'
diff_fall u64 0 u64 0 bool 'return a == 0 || b / b == 1;'
diff_fall u64 1 u64 0 bool 'return b != 0 && a / b > 0;'

# Vergleiche im if (die Form der Schutzbedingungen) und lokales con
diff_fall u32 0 u32 1 bool 'if (a - b < 100) { return true; } return false;'
diff_fall u64 0 u64 1 bool 'if (a - b < 100) { return true; } return false;'
diff_fall u32 0 u32 1 bool 'var k: u32 := 100; if (a - b < k) { return true; } return false;'
diff_fall u32 0 u32 1 bool 'con K: u32 := 100; return a - b < K;'
diff_fall u32 0 u32 1 bool 'con K: u32 := 100; if (a - b < K) { return true; } return false;'
# `as bool` normalisiert zur Laufzeit; nicht nachgebildet, also abgewiesen
rumpf 'fn w(a: u64): bool { return a as bool; }'
modell w 'result == true' 'a:u64:[2 .. 2]'
pruefe "as bool" UNSUPPORTED - "Cast auf diesen Typ"

# ── Division ohne Ergebnis ist eine Verletzung ──────────────────────────────
rumpf 'fn d(a: u32, b: u32): bool { return a / b <= a; }'
modell d 'result == true' 'a:u32:[0 .. 3]' 'b:u32:[0 .. 3]'
pruefe "Division durch null" FAIL EXHAUSTIVE "Division ohne definiertes Ergebnis"

# ── B01: nur grobe Schranke -> UNPROVEN mit Ursache ─────────────────────────
rumpf 'fn q(a: u64, b: u64): bool { if (a > 1000) { return false; } if (b > 1000) { return false; } return a * b <= 1000000; }'
modell q 'result == (math(a) <= 1000 && math(b) <= 1000)' a:u64: b:u64:
pruefe "B01 nichtlinear" UNPROVEN - "nichtlineares Produkt"
rumpf 'fn h(a: u64): bool { while (a < 3) { return false; } return true; }'
modell h 'result == true' a:u64:
pruefe "B01 Schleife" UNSUPPORTED - "nicht unterstuetzt: Anweisung"
rumpf 'fn h2(a: u64): bool { return a < 3; }
fn h(a: u64): bool { return h2(a); }'
modell h 'result == true' a:u64:
pruefe "Aufruf" UNSUPPORTED - "nicht unterstuetzt: Aufruf in Zeile"

# ── B02: Budget erschoepft ─────────────────────────────────────────────────
rumpf "$GUT"
modell gut "$SOLL" c:u32: i:u32: t:u32: need:u32:
sed -i 's/^ensures/budget 3\nensures/' m.fdc
pruefe "B02 Budget" UNPROVEN - "Budget erschoepft"
# Abbruch des Pruefers: kein Bericht
rumpf "$GUT"
modell gut "$SOLL" 'c:u32:[0 .. 4095]' 'i:u32:[0 .. 4095]' 't:u32:[0 .. 0]' 'need:u32:[0 .. 0]'
sed -i 's/^ensures/budget 100000000\nensures/' m.fdc
rm -f r.json
timeout -s KILL 0.5 "$LYXC" --std-path="$ROOT" g.lyx -o g --fdc-model m.fdc --evidence-report r.json > log 2>&1; rc=$?
{ [ $rc -eq 124 ] || [ $rc -eq 137 ]; } && [ ! -e r.json ] && ok || no "B02 Abbruch" "rc=$rc $(ls r.json 2>/dev/null)"

# ── u64-Ergebnis mit Umlauf ist riesig, nicht negativ ──────────────────────
rumpf 'fn rest(c: u64, u: u64): u64 { return c - u; }'
modell rest 'result == math(c) - math(u)' 'c:u64:[0 .. 100]' 'u:u64:[0 .. 100]'
pruefe "u64-Ergebnis laeuft um" FAIL EXHAUSTIVE "Nachbedingung verletzt"
modell rest 'result + 1 > 0' 'c:u64:[0 .. 100]' 'u:u64:[0 .. 100]'
pruefe "u64-Umlauf in einer Rechnung mit result" UNPROVEN - ""
# widerspruechliche Annahmen: nie PASS
modell rest 'result == 0' 'c:u64:[0 .. 100]' 'u:u64:[0 .. 100]'
sed -i 's/^ensures/assume c > 100 owner "a" source "b"\nensures/' m.fdc
pruefe "leere Domaene" UNPROVEN - "keine zulaessige Belegung"

# ── Benannte Konstante: nur int64. u64 vergleicht der Codegen vorzeichenlos ──
rumpf 'con G: int64 := 5;
fn kl(a: int64): bool { return a < G; }'
modell kl 'result == (a < 5)' 'a:int64:[0 .. 9]'
pruefe "con int64" PASS EXHAUSTIVE ""
rumpf 'con G: u64 := 5;
fn kl(a: int64): bool { return a < G; }'
modell kl 'result == (a < 5)' 'a:int64:[0 .. 9]'
pruefe "con u64" UNSUPPORTED - "Name ohne Modellzeile"

# ── Ziel ohne Maschinensemantik ─────────────────────────────────────────────
rumpf "$GUT"
modell gut "$SOLL" c:u32: i:u32: t:u32: need:u32:
rm -f r.json
if "$LYXC" --std-path="$ROOT" g.lyx -o g --target=arm64 --fdc-model m.fdc --evidence-report r.json > log 2>&1; then
  grep -q '"status": *"UNSUPPORTED"' r.json && grep -qF 'nur fuer x86_64-linux' log && ok || no "arm64" "$(grep -m2 LYX log)"
else no "arm64 Bau" "$(grep -m2 error log)"; fi

echo "Ergebnis: $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
