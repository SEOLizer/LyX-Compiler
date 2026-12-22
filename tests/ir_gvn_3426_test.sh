#!/usr/bin/env bash
# tests/ir_gvn_3426_test.sh -- #3426: Wertnummerierung ueber Grundbloecke,
# Speicher-CSE, Gleitkomma-Faltung und mehrere Halter je Wertnummer
# (src/ir_gvn.lyx), gemessen am Abzug nach Stage 6 UND am Wert unter qemu.
#
# Je Fall drei Teile:
#   * ZAEHLUNG: Befehle OP in `rechne` im Abzug --dump-ir=nach, -O0 gegen -O2
#     (bei -O0 laeuft Stage 6 nicht, der Abzug ist die Eingabe);
#   * WERT: das Programm rechnet auf arm64 und riscv64 bei -O0 und -O2 dasselbe;
#   * GEGENPROBE, die bleiben muss -- ein Pass, der alles zusammenlegt, haette
#     die Zaehlungen auch erfuellt (Lehre aus #1823). Die Gegenproben sind die
#     Stellen, an denen der Wert zwischen zwei gleichen Ausdruecken wechselt
#     (Zuweisung, Schreiben in den Speicher, Aufruf, Zusammenfluss, Schleife).
#
# Am Ende ein Differenztest: erzeugte Programme (Ganzzahl, Speicher, Gleitkomma
# mit Konstanten, Verzweigungen, Schleifen) rechnen bei -O0 und -O2 dasselbe.
#
# Stage 6 laeuft nur auf den IR-Zielen; x86-64 erzeugt direkt aus dem AST.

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

# zaehle QUELLE OPT OP -> Anzahl der Befehle OP in `rechne`
zaehle() {
  printf '%s' "$1" > "$TMP/z.lyx"
  "$LYXC" "$2" --std-path="$ROOT" --target=arm64 --dump-ir=nach "$TMP/z.lyx" -o "$TMP/z.bin" > "$TMP/z.dump" 2>&1 || { echo -1; return; }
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

vergleiche() { # NAME QUELLE OP ERW_O0 ERW_O2
  local a b
  a="$(zaehle "$2" -O0 "$3")"; b="$(zaehle "$2" -O2 "$3")"
  if [ "$a" = "$4" ] && [ "$b" = "$5" ]; then ok "$1: $3 -O0=$a -O2=$b"
  else no "$1" "$3: -O0=$a (erwartet $4), -O2=$b (erwartet $5)"; fi
}

# wert NAME QUELLE ERW -> rc auf arm64 und riscv64, -O0 und -O2, alle gleich ERW
# und gleich dem rc des x86-64-Erzeugnisses (AST-Weg, ohne IR-Optimierer).
wert() {
  printf '%s' "$2" > "$TMP/w.lyx"
  local z o rc emu x86
  "$LYXC" --std-path="$ROOT" "$TMP/w.lyx" -o "$TMP/w.x86" >"$TMP/w.log" 2>&1
  (cd "$TMP"; timeout 60 "$TMP/w.x86" >/dev/null 2>&1); x86=$?
  if [ "$x86" = "$3" ]; then ok "$1 [x86-64] rc=$x86"; else no "$1 [x86-64]" "rc=$x86 statt $3 -- die Erwartung stimmt nicht"; fi
  for z in arm64 riscv64; do
    emu="$QEMU_ARM64"; [ "$z" = riscv64 ] && emu="$QEMU_RISCV64"
    for o in -O0 -O2; do
      rm -f "$TMP/w.bin"
      if ! "$LYXC" $o --std-path="$ROOT" --target=$z "$TMP/w.lyx" -o "$TMP/w.bin" >"$TMP/w.log" 2>&1; then
        no "$1 [$z $o]" "uebersetzt nicht: $(grep -m1 -i error "$TMP/w.log")"; continue
      fi
      (cd "$TMP"; timeout 60 "$emu" "$TMP/w.bin" >/dev/null 2>&1); rc=$?
      if [ "$rc" = "$3" ]; then ok "$1 [$z $o] rc=$rc"; else no "$1 [$z $o]" "rc=$rc statt $3"; fi
    done
  done
}

# ---------------------------------------------------------------------------
# 1. Ausdruecke ueber Grundbloecke (GVN)
# ---------------------------------------------------------------------------
# x := a*b+c im Eintritt; beide Zweige rechnen es noch einmal.
Q_GVN='fn rechne(a: int64, b: int64, c: int64): int64 { var x: int64 := a * b + c; var r: int64 := 0; if (c > 0) { r := a * b + c; } else { r := a * b + c + 1; } return x + r; }
fn main(): int64 { return rechne(3, 4, 5) + rechne(3, 4, 0 - 2); }'
# a ist zwischen den beiden Ausdruecken geschrieben worden.
Q_G_ZUW='fn rechne(a: int64, b: int64, c: int64): int64 { var x: int64 := a * b + c; var r: int64 := 0; if (c > 0) { a := a + 1; r := a * b + c; } else { r := 0 - 1; } return x + r; }
fn main(): int64 { return rechne(3, 4, 5) + rechne(3, 4, 0 - 2); }'
# Zusammenfluss: der Zweig, der a*b rechnet, dominiert die Stelle dahinter nicht.
Q_G_JOIN='fn rechne(a: int64, b: int64, c: int64): int64 { var u: int64 := 0; if (c > 0) { u := a * b; } else { u := 0; } var v: int64 := a * b; return u - v; }
fn main(): int64 { return rechne(3, 4, 5) + rechne(3, 4, 0 - 2); }'
# Schleife, die a veraendert: a*b darf nicht auf die Rechnung vor der Schleife zurueckgehen.
Q_G_SCHL='fn rechne(a: int64, b: int64, n: int64): int64 { var s: int64 := 0; var i: int64 := 0; var k: int64 := a * b; while (i < n) { a := a + 1; s := s + a * b; i := i + 1; } return s + k; }
fn main(): int64 { return rechne(3, 4, 5); }'
# Schleife, die a und b nicht veraendert: a*b geht auf k zurueck (ueber den Zusammenfluss am Kopf).
Q_G_INV='fn rechne(a: int64, b: int64, n: int64): int64 { var s: int64 := 0; var i: int64 := 0; var k: int64 := a * b; while (i < n) { s := s + a * b; i := i + 1; } return s + k; }
fn main(): int64 { return rechne(3, 4, 5); }'

vergleiche "GVN: zwei Zweige rechnen a*b+c noch einmal" "$Q_GVN" irMul 3 1
vergleiche "GVN: zwei Zweige (Additionen)" "$Q_GVN" irAdd 5 3
vergleiche "GEGENPROBE: a im Zweig geschrieben" "$Q_G_ZUW" irMul 2 2
vergleiche "GEGENPROBE: Zusammenfluss" "$Q_G_JOIN" irMul 2 2
vergleiche "GEGENPROBE: Schleife veraendert a" "$Q_G_SCHL" irMul 2 2
vergleiche "GVN: Schleife mit unveraenderten Operanden" "$Q_G_INV" irMul 2 1
wert "GVN Wert" "$Q_GVN" 55
wert "GEGENPROBE Zuweisung Wert" "$Q_G_ZUW" 47
wert "GEGENPROBE Zusammenfluss Wert" "$Q_G_JOIN" 244
wert "GEGENPROBE Schleife Wert" "$Q_G_SCHL" 132
wert "Schleife invariant Wert" "$Q_G_INV" 72

# ---------------------------------------------------------------------------
# 2. Speicher-CSE
# ---------------------------------------------------------------------------
Q_GLOB='var g: int64 := 5;
fn rechne(n: int64): int64 { var a: int64 := g; var s: int64 := 0; if (n > 0) { s := g; } return a * 10 + s; }
fn main(): int64 { return rechne(1); }'
Q_FELD='type Q = class { a: int64; b: int64; }
fn rechne(p: Q, n: int64): int64 { var x: int64 := p.a; var s: int64 := 0; if (n > 0) { s := p.a; } else { s := p.a + 1; } return x * 10 + s; }
fn main(): int64 { var q: Q := new Q(); q.a := 3; q.b := 4; return rechne(q, 1); }'
# Aufruf dazwischen, der die Globale aendert
Q_M_RUF='var g: int64 := 5;
fn setz() { g := 9; }
fn rechne(n: int64): int64 { var a: int64 := g; setz(); var s: int64 := g; return a * 10 + s; }
fn main(): int64 { return rechne(1); }'
# Schreiben der Globalen dazwischen
Q_M_STORE='var g: int64 := 5;
fn rechne(n: int64): int64 { var a: int64 := g; g := n + 2; var s: int64 := g; return a * 10 + s; }
fn main(): int64 { return rechne(1); }'
# Schreiben ueber den Zeiger dazwischen
Q_M_FELD='type Q = class { a: int64; b: int64; }
fn rechne(p: Q, n: int64): int64 { var x: int64 := p.a; p.a := n + 4; var s: int64 := p.a; return x * 10 + s; }
fn main(): int64 { var q: Q := new Q(); q.a := 3; q.b := 4; return rechne(q, 1); }'
# Schreiben in EINEM Zweig, danach Zusammenfluss
Q_M_JOIN='var g: int64 := 5;
fn rechne(n: int64): int64 { var a: int64 := g; if (n > 0) { g := 7; } var s: int64 := g; return a * 10 + s; }
fn main(): int64 { return rechne(1); }'
# Schreiben in der Schleife (Kopf ist ein Zusammenfluss)
Q_M_SCHL='var g: int64 := 1;
fn rechne(n: int64): int64 { var i: int64 := 0; var s: int64 := 0; while (i < n) { s := s + g; g := g + g; i := i + 1; } return s; }
fn main(): int64 { return rechne(5); }'
# peek ist ein Aufruf (MMIO): beide Lesezugriffe bleiben
Q_PEEK='import std.alloc;
fn rechne(p: int64): int64 { return peek64(p) + peek64(p); }
fn main(): int64 { var b: int64 := alloc(8); poke64(b, 21); return rechne(b); }'

vergleiche "Speicher: LOAD_GLOBAL ueber einen Zweig" "$Q_GLOB" irLoadGlobal 2 1
vergleiche "Speicher: LOAD_FIELD ueber zwei Zweige" "$Q_FELD" irLoadField 3 1
vergleiche "GEGENPROBE: Aufruf aendert die Globale" "$Q_M_RUF" irLoadGlobal 2 2
vergleiche "GEGENPROBE: Store auf die Globale" "$Q_M_STORE" irLoadGlobal 2 2
vergleiche "GEGENPROBE: Store auf das Feld" "$Q_M_FELD" irLoadField 2 2
# #3850: Zuweisung an ein Local, dessen Adresse genommen ist (STORE_LOCAL auf einen
# nicht einfachen Platz): das Feld dahinter liest denselben Speicher. Faellt das
# Verwerfen der Speicherepoche an dieser Stelle weg, werden beide Lesungen eine
# (LOAD_FIELD 1 statt 2) und das Ergebnis lautet 404 statt 405.
Q_M_ADR='type Q = class { v: int64; }
fn rechne(n: int64): int64 { var x: int64 := n; var p: int64 := @x; var q: Q := p as Q; var a: int64 := q.v; x := n + 1; var b: int64 := q.v; return a * 100 + b; }
fn main(): int64 { return rechne(4) - 400; }'
vergleiche "GEGENPROBE: Store auf ein Local mit genommener Adresse" "$Q_M_ADR" irLoadField 2 2
wert "GEGENPROBE Adress-Local Wert" "$Q_M_ADR" 5
vergleiche "GEGENPROBE: Store in einem Zweig, dann Zusammenfluss" "$Q_M_JOIN" irLoadGlobal 2 2
vergleiche "GEGENPROBE: peek64 bleibt ein Aufruf" "$Q_PEEK" irCallBuiltin 2 2
wert "Speicher Globale" "$Q_GLOB" 55
wert "Speicher Feld" "$Q_FELD" 33
wert "GEGENPROBE Aufruf Wert" "$Q_M_RUF" 59
wert "GEGENPROBE Store Wert" "$Q_M_STORE" 53
wert "GEGENPROBE Feldstore Wert" "$Q_M_FELD" 35
wert "GEGENPROBE Zusammenfluss Speicher Wert" "$Q_M_JOIN" 57
wert "GEGENPROBE Schleife Speicher Wert" "$Q_M_SCHL" 31
wert "peek64 Wert" "$Q_PEEK" 42

# ---------------------------------------------------------------------------
# 3. mehrere Halter je Wertnummer
# ---------------------------------------------------------------------------
# h1 und h2 halten a*b; h1 wird ueberschrieben, h2 haelt weiter: h3 geht auf h2 zurueck.
# (h1 := a*b ist eine Zuweisung: sein Temp ist nach der Anweisung frei und scheidet als Halter aus.)
Q_HALT='fn rechne(a: int64, b: int64): int64 { var h1: int64 := 0; h1 := a * b; var h2: int64 := h1; h1 := 0; var u: int64 := h2 + 1; var h3: int64 := a * b; return h1 + u + h3 + h2; }
fn main(): int64 { return rechne(3, 4); }'
# beide Halter ueberschrieben: h3 muss neu rechnen
Q_H_GEG='fn rechne(a: int64, b: int64): int64 { var h1: int64 := 0; h1 := a * b; var h2: int64 := h1; h1 := 0; h2 := 1; var u: int64 := h2 + 1; var h3: int64 := a * b; return h1 + u + h3 + h2; }
fn main(): int64 { return rechne(3, 4); }'
vergleiche "Halter: zweite Variable haelt den Wert" "$Q_HALT" irMul 2 1
vergleiche "GEGENPROBE: beide Halter ueberschrieben" "$Q_H_GEG" irMul 2 1   # #3153: SCCP/DCE streichen das tote erste a*b; h3 rechnet neu, also bleibt genau ein mul
wert "GEGENPROBE beide Halter ueberschrieben Wert" "$Q_H_GEG" 15
wert "Halter Wert" "$Q_HALT" 37
wert "GEGENPROBE Halter Wert" "$Q_H_GEG" 15

# ---------------------------------------------------------------------------
# 4. Gleitkomma-Faltung
# ---------------------------------------------------------------------------
Q_FP='fn rechne(): int64 { return ((1.5 * 4.0 + 0.25) - 0.25) as int64; }
fn main(): int64 { return rechne(); }'
Q_FPV='fn rechne(): int64 { var c: bool := (1.5 * 2.0) < 3.5; if (c) { return 7; } return 9; }
fn main(): int64 { return rechne(); }'
Q_FPN='fn rechne(): int64 { return 0 - ((0.0 - 2.5) * 2.0) as int64; }
fn main(): int64 { return rechne(); }'
# Ganzzahl -> f64 und Negation auf Konstanten
Q_FPI='fn rechne(): int64 { return (((10 - 3) as f64) * 0.5 + (-(1.5 * 2.0)) + 9.0) as int64; }
fn main(): int64 { return rechne(); }'
# NaN: das Bitmuster haengt am Ziel (x86: Vorzeichenbit gesetzt, arm64/riscv nicht) -- nicht falten.
Q_NAN='import std.alloc;
fn rechne(): int64 { var n: f64 := 0.0 / 0.0; var p: int64 := alloc(8); pokef64(p, n); return (peek64(p) >> 56) & 255; }
fn main(): int64 { return rechne(); }'
# Ueberlauf nach unendlich ist exakt und wird gefaltet; 1/0 ebenso.
Q_INF='import std.alloc;
fn rechne(): int64 { var p: int64 := alloc(8); pokef64(p, 1.0 / 0.0); return (peek64(p) >> 52) & 2047; }
fn main(): int64 { return rechne(); }'
vergleiche "FP: Multiplikation gefaltet" "$Q_FP" irFMul 1 0
vergleiche "FP: Addition gefaltet" "$Q_FP" irFAdd 1 0
vergleiche "FP: Subtraktion gefaltet" "$Q_FP" irFSub 1 0
vergleiche "FP: FTOI gefaltet" "$Q_FP" irFToI 1 0
vergleiche "FP: Vergleich gefaltet" "$Q_FPV" irFCmpLt 1 0
vergleiche "FP: Multiplikation vor dem Vergleich gefaltet" "$Q_FPV" irFMul 1 0
vergleiche "FP: ITOF gefaltet" "$Q_FPI" irIToF 1 0
vergleiche "FP: FNEG gefaltet" "$Q_FPI" irFNeg 1 0
vergleiche "GEGENPROBE: 0.0/0.0 bleibt eine Division" "$Q_NAN" irFDiv 1 1
vergleiche "FP: 1.0/0.0 gefaltet" "$Q_INF" irFDiv 1 0
wert "FP Wert" "$Q_FP" 6
wert "FP Vergleich Wert" "$Q_FPV" 7
wert "FP Negation Wert" "$Q_FPN" 5
wert "FP ITOF/FNEG Wert" "$Q_FPI" 9
wert "FP unendlich Wert" "$Q_INF" 255

# NaN: -O0 und -O2 liefern dieselben Bits auf JEDEM Ziel (die Faltung auf dem
# x86-Wirt haette 0xFF statt 0x7F geliefert).
printf '%s' "$Q_NAN" > "$TMP/n.lyx"
for z in arm64 riscv64; do
  emu="$QEMU_ARM64"; [ "$z" = riscv64 ] && emu="$QEMU_RISCV64"
  r=""
  for o in -O0 -O2; do
    "$LYXC" $o --std-path="$ROOT" --target=$z "$TMP/n.lyx" -o "$TMP/n.bin" >/dev/null 2>&1
    (cd "$TMP"; timeout 60 "$emu" "$TMP/n.bin" >/dev/null 2>&1); r="$r $?"
  done
  set -- $r
  if [ "$1" = "$2" ]; then ok "NaN-Bits [$z]: -O0 = -O2 = $1"; else no "NaN-Bits [$z]" "-O0=$1 -O2=$2"; fi
done

# ---------------------------------------------------------------------------
# 5. Differenztest: erzeugte Programme, -O0 gegen -O2
# ---------------------------------------------------------------------------
python3 -I - "$TMP" <<'PY'
import random, sys
tmp = sys.argv[1]
def prog(seed):
    r = random.Random(seed)
    L = []
    L.append('import src.std.io;')
    L.append('type Q = class { a: int64; b: int64; c: int64; }')
    L.append('var g0: int64 := 3;')
    L.append('var g1: int64 := 11;')
    L.append('fn bump(): int64 { g0 := g0 + 1; return g0; }')
    nf = 14
    cnt = [0]
    for f in range(nf):
        vs = ['v%d' % k for k in range(5)]
        def iexpr(d=0):
            c = r.random()
            if d > 2 or c < 0.25: return r.choice(vs + ['a', 'b', str(r.randint(-5, 9))])
            if c < 0.35: return 'g%d' % r.randint(0, 1)
            if c < 0.45: return 'p.' + r.choice('abc')
            if c < 0.5: return 'bump()'
            return '(%s %s %s)' % (iexpr(d+1), r.choice(['+', '-', '*', '+', '*']), iexpr(d+1))
        def fexpr(d=0):
            c = r.random()
            if d > 2 or c < 0.3: return r.choice(['f0', 'f1', '%d.%d' % (r.randint(0, 5), r.randint(0, 9)), '0.0', '1.0e300'])
            if c < 0.4: return '(%s as f64)' % iexpr(2)
            return '(%s %s %s)' % (fexpr(d+1), r.choice(['+', '-', '*', '/']), fexpr(d+1))
        def stmt(d):
            c = r.random()
            if c < 0.30: return '%s := %s;' % (r.choice(vs), iexpr())
            if c < 0.40: return 'g%d := %s;' % (r.randint(0, 1), iexpr())
            if c < 0.50: return 'p.%s := %s;' % (r.choice('abc'), iexpr())
            if c < 0.60: return 'f%d := %s;' % (r.randint(0, 1), fexpr())
            if c < 0.70 and d < 3:
                return 'if (%s %s %s) { %s } else { %s }' % (iexpr(), r.choice(['<', '>', '==', '!=']), iexpr(), block(d+1), block(d+1))
            if c < 0.78 and d < 2:
                cnt[0] += 1; k = cnt[0]
                return 'var lp%d: int64 := 0; while (lp%d < %d) { %s lp%d := lp%d + 1; }' % (k, k, r.randint(1, 4), block(d+1), k, k)
            if c < 0.85: return 'if (%s %s %s) { %s }' % (fexpr(), r.choice(['<', '>', '<=']), fexpr(), block(d+1))
            return 's := s * 31 + %s;' % iexpr()
        def block(d):
            return ' '.join(stmt(d) for _ in range(r.randint(1, 3)))
        L.append('fn f%d(p: Q, a: int64, b: int64): int64 {' % f)
        L.append('  var s: int64 := 7; var f0: f64 := 1.5; var f1: f64 := 0.25;')
        for k in range(5): L.append('  var v%d: int64 := %s;' % (k, r.choice(['a', 'b', str(r.randint(0, 9))])))
        for _ in range(r.randint(4, 9)): L.append('  ' + stmt(0))
        L.append('  var pb: int64 := alloc(8); pokef64(pb, f0 + f1); s := s * 31 + peek64(pb) + v0 + v1 * 3 + v2 * 5 + v3 * 7 + v4 * 9;')
        L.append('  return s;')
        L.append('}')
    L.append('fn main(): int64 {')
    L.append('  var q: Q := new Q(); q.a := 2; q.b := 5; q.c := 9;')
    L.append('  var t: int64 := 0;')
    for f in range(nf):
        L.append('  t := t * 1000003 + f%d(q, %d, %d); PrintInt(t); PrintLn();' % (f, r.randint(-3, 7), r.randint(-3, 7)))
    L.append('  return 0;')
    L.append('}')
    return '\n'.join(L) + '\n'
for s in range(1, 9):
    open('%s/rnd%d.lyx' % (tmp, s), 'w').write(prog(s))
PY
for s in 1 2 3 4 5 6 7 8; do
  for z in arm64 riscv64; do
    emu="$QEMU_ARM64"; [ "$z" = riscv64 ] && emu="$QEMU_RISCV64"
    for o in -O0 -O2; do
      "$LYXC" $o --target=$z --std-path="$ROOT" "$TMP/rnd$s.lyx" -o "$TMP/rnd$s.$z$o" >"$TMP/rnd.log" 2>&1 \
        || { no "Differenz rnd$s [$z $o]" "uebersetzt nicht: $(grep -m1 -i error "$TMP/rnd.log")"; continue; }
      (cd "$TMP"; timeout 120 "$emu" "$TMP/rnd$s.$z$o" > "$TMP/rnd$s.$z$o.out" 2>&1)
    done
    if [ -s "$TMP/rnd$s.$z-O0.out" ] && cmp -s "$TMP/rnd$s.$z-O0.out" "$TMP/rnd$s.$z-O2.out"; then
      ok "Differenz rnd$s [$z]: -O0 = -O2 ($(wc -l < "$TMP/rnd$s.$z-O0.out") Zeilen)"
    else no "Differenz rnd$s [$z]" "Ausgaben weichen ab oder fehlen"; fi
  done
done

echo "ir_gvn_3426: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
