#!/usr/bin/env bash
# tests/ir_passe_wirkung_3144_3145_test.sh — #3144 (CSE), #3145 (Kopienweitergabe, tote Variablen,
# Strength Reduction, unerreichbarer Code) und #2897 (--dump-ir=nach): jeder
# IR-Pass WIRKT, gemessen am Erzeugnis und nicht am Zaehler des Passes.
#
# Die IR-Pass-Kette (Stage 6) laeuft nur auf den IR-Zielen (arm64, riscv64,
# lyxos, ...). Auf x86-64 erzeugt cg direkt aus dem AST und erreicht Stage 6
# nie (#3144) -- dort gibt es von diesen Paessen nichts zu messen, und der Test
# behauptet es auch nicht.
#
# Gemessen wird so:
#   * Befehle der Funktion `rechne` im Abzug `--dump-ir=nach` (#2897), -O2
#     gegen -O0 (bei -O0 laeuft Stage 6 nicht, der Abzug ist die Eingabe);
#   * der WERT des Programms auf arm64 und riscv64 unter qemu bei -O0 und -O2
#     (ein Pass, der nur Befehle loescht, wuerde das Ergebnis verfaelschen);
#   * die Dateigroesse des Erzeugnisses: die Befehle verschwinden wirklich aus
#     dem Abbild, sie bleiben nicht als tote Konstantenablage stehen.
#
# BEIDE SEITEN (Lehre aus #1823): neben dem Fall, der verschwinden muss, steht
# der, der bleiben muss -- `a := x + y; x := 0; b := x + y` rechnet zweimal,
# und ein Pass, der nur das Verschwinden prueft, waere auch von einem erfuellt,
# der jede Addition streicht.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"
. "$(dirname "$0")/lib/qemu.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
ulimit -c 0
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

if [ -z "$QEMU_ARM64" ] || [ -z "$QEMU_RISCV64" ]; then
  no "qemu" "beide Emulatoren (arm64, riscv64) werden gebraucht"
fi

# zaehle QUELLE OPT OP -> Anzahl der Befehle OP in `rechne` (Abzug nach Stage 6)
zaehle() {
  printf '%s' "$1" > "$TMP/z.lyx"
  "$LYXC" "$2" --target=arm64 --dump-ir=nach "$TMP/z.lyx" -o "$TMP/z.bin" > "$TMP/z.dump" 2>&1 || { echo -1; return; }
  python3 -I - "$TMP/z.dump" "$3" <<'PY'
import re,sys
t=open(sys.argv[1]).read().split('\n'); op=sys.argv[2]
ins={}
fn=None
for l in t:
    m=re.match(r'^(\d+): (\w+)', l)
    if m: ins[int(m.group(1))]=m.group(2)
    m=re.match(r'^fn \d+ rechne instrs@(\d+) n=(\d+)', l)
    if m: fn=(int(m.group(1)),int(m.group(2)))
if fn is None: print(-1); sys.exit()
a,n=fn
print(sum(1 for i in range(a,a+n) if ins.get(i)==op))
PY
}

# Quellen: nur `rechne` und `main`, damit der Abzug keine Importe enthaelt.
Q_VIER='fn rechne(x: int64, y: int64): int64 { return (x + y) + (x + y) + (x + y) + (x + y); }
fn main(): int64 { return rechne(3, 4); }'
Q_ZUW='fn rechne(x: int64, y: int64): int64 { var a: int64 := x + y; var b: int64 := x + y; return a * b; }
fn main(): int64 { return rechne(3, 4); }'
Q_GEGEN='fn rechne(x: int64, y: int64): int64 { var a: int64 := x + y; x := y + 1; var b: int64 := x + y; return a * 10 + b; }
fn main(): int64 { return rechne(3, 4); }'
# x liegt im Speicher (Adresse genommen): ein Schreiben ueber den Zeiger aendert x,
# die zweite Summe darf NICHT zur Kopie der ersten werden. Dazu eine Schleife,
# in der Variablen je Durchlauf neue Werte haben (Block-Neubeginn am LABEL).
Q_ADR='fn rechne(x: int64, y: int64): int64 { var a: int64 := x + y; var p: int64 := @x; poke64(p, 100); var b: int64 := x + y; return a * 1000 + b; }
fn schleife(n: int64): int64 { var s: int64 := 0; var i: int64 := 0; while (i < n) { var t: int64 := i + 1; s := s + t * t + (i + 1); i := i + 1; } return s; }
fn main(): int64 { return rechne(3, 4) + schleife(5); }'
# Konstantenfaltung: `3 + 4 + x` -> eine Addition weniger.
Q_FALT='fn rechne(x: int64): int64 { return 3 + 4 + x; }
fn main(): int64 { return rechne(5); }'
# Lambda erfasst x (per Wert), die aeussere Funktion liest x danach nie selbst:
# die Zuweisung an x darf nicht als tot gelten, und a := x; g(); b := x bleibt richtig.
Q_CL='fn rechne(n: int64): int64 { var x: int64 := n * 7 + 3; var f := fn(d: int64): int64 { return x + d; }; var y: int64 := n * 7 + 3; return f(5) + y; }
fn zwei(n: int64): int64 { var x: int64 := n + 1; var g := fn(): int64 { x := x + 2; return x; }; var a: int64 := x; var r: int64 := g(); var b: int64 := x; return r * 100 + a * 10 + b; }
fn main(): int64 { return rechne(4) + zwei(3); }'
Q_KOPIE='fn rechne(x: int64): int64 { var a: int64 := x; var b: int64 := a; return b; }
fn main(): int64 { return rechne(9); }'
Q_TOT='fn rechne(x: int64, y: int64): int64 { var tot1: int64 := x * y + 17; var tot2: int64 := tot1 * 3; return x; }
fn main(): int64 { return rechne(5, 6); }'
Q_LEBT='fn rechne(x: int64, y: int64): int64 { var lebt: int64 := x * y + 17; return lebt; }
fn main(): int64 { return rechne(5, 6); }'
Q_STRK='fn rechne(x: int64): int64 { return x * 8 + 0; }
fn main(): int64 { return rechne(5); }'
Q_EINS='fn rechne(x: int64): int64 { return x * 1; }
fn main(): int64 { return rechne(5); }'
Q_UNERR='fn rechne(x: int64): int64 { return x; var z: int64 := x * 12345; return z; }
fn main(): int64 { return rechne(5); }'

# gleich: je Fall muss -O2 weniger Befehle OP haben als -O0 (und zwar genau ERW)
vergleiche() { # NAME QUELLE OP ERW_O0 ERW_O2
  local a b
  a="$(zaehle "$2" -O0 "$3")"; b="$(zaehle "$2" -O2 "$3")"
  if [ "$a" = "$4" ] && [ "$b" = "$5" ]; then ok "$1: $3 -O0=$a -O2=$b"
  else no "$1" "$3: -O0=$a (erwartet $4), -O2=$b (erwartet $5)"; fi
}

vergleiche "CSE in einem Ausdruck (4 Summen)" "$Q_VIER" irAdd 7 4
vergleiche "CSE ueber eine Zuweisung hinweg"  "$Q_ZUW"  irAdd 2 1
# drei Summen: a, b und die Summe a * 10 + b; b darf NICHT zur Kopie von a werden
# x := y + 1 statt x := 0: mit 0 faltet SCCP/GVN die zweite Summe zu y, dann fehlte der Beleg, dass b nicht zur Kopie von a wird.
vergleiche "GEGENPROBE: x zwischendurch geschrieben, beide Summen bleiben" "$Q_GEGEN" irAdd 4 4
vergleiche "GEGENPROBE: Adresse von x genommen, beide Summen bleiben" "$Q_ADR" irAdd 3 3
vergleiche "Konstantenfaltung 3 + 4 + x" "$Q_FALT" irAdd 2 1
vergleiche "Kopienkette a := x; b := a: Zuweisungen" "$Q_KOPIE" irStoreLocal 3 1
vergleiche "tote Variablen: Multiplikationen"  "$Q_TOT" irMul 2 0
vergleiche "tote Variablen: Addition"          "$Q_TOT" irAdd 1 0
vergleiche "GEGENPROBE: gelesene Variable bleibt" "$Q_LEBT" irMul 1 1
vergleiche "x * 8 wird geschoben"   "$Q_STRK" irMul 1 0
vergleiche "x * 8 wird geschoben (Schiebung)" "$Q_STRK" irShl 0 1
vergleiche "x + 0 verschwindet"     "$Q_STRK" irAdd 1 0
vergleiche "x * 1 ist keine Schiebung" "$Q_EINS" irShl 0 0
vergleiche "Code hinter return entfaellt" "$Q_UNERR" irMul 1 0

# Gesamtzahl der Befehle: die Kopienkette schrumpft messbar
n0="$(printf '%s' "$Q_KOPIE" > "$TMP/k.lyx"; "$LYXC" -O0 --target=arm64 --dump-ir=nach "$TMP/k.lyx" -o "$TMP/k.bin" 2>&1 | grep -c '^[0-9]*: ir')"
n2="$("$LYXC" -O2 --target=arm64 --dump-ir=nach "$TMP/k.lyx" -o "$TMP/k.bin" 2>&1 | grep -c '^[0-9]*: ir')"
if [ "$n2" -lt "$n0" ] 2>/dev/null; then ok "Kopienkette: Befehle gesamt $n0 -> $n2"; else no "Kopienkette Befehlszahl" "$n0 -> $n2"; fi

# Wert und Groesse auf arm64 und riscv64
lauf() { # NAME QUELLE ERWARTETER_RC
  printf '%s' "$2" > "$TMP/l.lyx"
  local z o rc sz0 sz2
  for z in arm64 riscv64; do
    local emu="$QEMU_ARM64"; [ "$z" = riscv64 ] && emu="$QEMU_RISCV64"
    for o in -O0 -O2; do
      rm -f "$TMP/l.$z$o"
      if ! "$LYXC" $o --target=$z "$TMP/l.lyx" -o "$TMP/l.$z$o" >"$TMP/l.log" 2>&1; then
        no "$1 [$z $o]" "uebersetzt nicht: $(grep -m1 -i error "$TMP/l.log")"; continue
      fi
      (cd "$TMP"; timeout 60 "$emu" "$TMP/l.$z$o" >/dev/null 2>&1); rc=$?
      if [ "$rc" = "$3" ]; then ok "$1 [$z $o] rc=$rc"; else no "$1 [$z $o]" "rc=$rc statt $3"; fi
    done
    sz0="$(stat -c %s "$TMP/l.$z-O0" 2>/dev/null)"; sz2="$(stat -c %s "$TMP/l.$z-O2" 2>/dev/null)"
    echo "   Groesse $1 [$z]: -O0=$sz0 -O2=$sz2"
    # Die Groesse des riscv64-Abbilds ist seitengranular (8456 in beiden Faellen);
    # dort tragen die Befehlszahlen oben, hier nur arm64.
    if [ "$4" = klein ] && [ "$z" = arm64 ]; then
      if [ -n "$sz0" ] && [ -n "$sz2" ] && [ "$sz2" -lt "$sz0" ]; then ok "$1 [$z]: -O2 kleiner als -O0"; else no "$1 [$z] Groesse" "-O0=$sz0 -O2=$sz2"; fi
    fi
  done
}
lauf "vier Summen"        "$Q_VIER"  28 klein
lauf "CSE Zuweisung"      "$Q_ZUW"   49 klein
lauf "GEGENPROBE Wert"    "$Q_GEGEN" 79 gleich   # a=7, x=y+1=5, b=x+y=9: 7*10+9
lauf "Adresse + Schleife" "$Q_ADR"   6  gleich
lauf "Konstantenfaltung"  "$Q_FALT"  12 gleich
lauf "Lambda erfasst x"   "$Q_CL"    199 gleich
lauf "Kopienkette"        "$Q_KOPIE" 9  klein
lauf "tote Variablen"     "$Q_TOT"   5  klein
lauf "Strength Reduction" "$Q_STRK"  40 gleich
lauf "unerreichbar"       "$Q_UNERR" 5  klein

# --dump-ir: Vorgabe unveraendert, =vor gleich, ungueltiger Wert scheitert laut
printf '%s' "$Q_ZUW" > "$TMP/d.lyx"
"$LYXC" --target=arm64 --dump-ir "$TMP/d.lyx" -o "$TMP/d.bin" > "$TMP/d0.txt" 2>&1
"$LYXC" --target=arm64 --dump-ir=vor "$TMP/d.lyx" -o "$TMP/d.bin" > "$TMP/d1.txt" 2>&1
if cmp -s "$TMP/d0.txt" "$TMP/d1.txt" && ! grep -q '=== IR' "$TMP/d0.txt" && grep -q 'irAdd' "$TMP/d0.txt"; then
  ok "--dump-ir und --dump-ir=vor: gleicher Abzug, ohne Ueberschrift"; else no "--dump-ir=vor" "weicht ab"; fi
"$LYXC" -O0 --target=arm64 --dump-ir=nach "$TMP/d.lyx" -o "$TMP/d.bin" > "$TMP/dn0.txt" 2>&1
sed -n '/=== IR nach Stage 6 ===/,$p' "$TMP/dn0.txt" | tail -n +2 > "$TMP/dn0.body"
tail -n +2 "$TMP/d0.txt" > "$TMP/d0.body"
if [ -s "$TMP/dn0.body" ] && cmp -s "$TMP/dn0.body" "$TMP/d0.body"; then ok "-O0 --dump-ir=nach erscheint und gleicht dem Abzug vor Stage 6"
else no "-O0 nach" "weicht ab oder fehlt"; fi
"$LYXC" --target=arm64 --dump-ir=beide "$TMP/d.lyx" -o "$TMP/d.bin" > "$TMP/db.txt" 2>&1
if grep -q '=== IR vor Stage 6 ===' "$TMP/db.txt" && grep -q '=== IR nach Stage 6 ===' "$TMP/db.txt"; then ok "=beide: beide Abzuege beschriftet"; else no "=beide" "Ueberschriften fehlen"; fi
msg="$("$LYXC" --target=arm64 --dump-ir=quark "$TMP/d.lyx" -o "$TMP/d.bin" 2>&1)"; rc=$?
if [ "$rc" != 0 ] && echo "$msg" | grep -q "vor, nach, beide"; then ok "--dump-ir=quark scheitert laut und nennt die erlaubten Werte"
else no "--dump-ir=quark" "rc=$rc: $msg"; fi
# x86: kein Stage 5, die Ueberschrift darf nicht leer gedruckt werden, wenn der Abzug fehlt
"$LYXC" --dump-ir=nach "$TMP/d.lyx" -o "$TMP/d.x86" > "$TMP/dx.txt" 2>&1
"$TMP/d.x86" >/dev/null 2>&1; rc=$?
if [ "$rc" = 49 ]; then ok "x86 --dump-ir=nach: Erzeugnis entsteht und rechnet weiter"; else no "x86 dump nach" "rc=$rc statt 49"; fi

# Compilatprofil: x86-64 hat den IR-Optimierer nicht (absent), die IR-Ziele schon
for z in x86_64 arm64; do
  ( cd "$TMP" && "$LYXC" --target=$z --compile-profile=$TMP/pr_$z.json "$TMP/d.lyx" -o "$TMP/pr_$z.bin" >/dev/null 2>&1 )
  w="$(python3 -I -c "
import json,sys
d=json.load(open('$TMP/pr_$z.json'))
print([x for x in d['coverage']['passes'] if x['pass_id']=='ir-optimize'][0]['decisions'])" 2>&1)"
  erw=not_instrumented; [ "$z" = x86_64 ] && erw=absent
  if [ "$w" = "$erw" ]; then ok "Profil ir-optimize [$z] = $erw"; else no "Profil ir-optimize [$z]" "'$w' statt $erw"; fi
done

echo "ir_passe_wirkung: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
