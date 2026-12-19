#!/usr/bin/env bash
# tests/ebnf_struktur_test.sh — #2931, #2932, #2933, #2934, #2935.
#
# Fuenf Befunde einer Runde, eine Ursache: die Grammatik wurde als Text
# gepflegt, nicht als Aufzaehlung. Abschnitt 19 von docs/ebnf.md fordert selbst
# "Every referenced nonterminal SHALL be defined exactly once" -- geprueft hat
# das niemand, und so standen in 1.2.61F ein undefiniertes Nichtterminal
# (CapabilitiesAttr, #2931), vier Doppeldefinitionen (HexDigit/RangeBound
# #2933, ExternFnDecl/UsesCallerCap #2934), ein Kommentar, der an `esp32*)`
# vorzeitig endete und DisposeExpr formal in Prosa stellte (#2932), und drei
# definierte, nirgends eingehaengte Regeln (#2935) in der Datei.
#
# Der Test prueft die STRUKTUR der Datei (nicht ihr Vorhandensein) und
# zusaetzlich die drei Konstrukte aus #2935 am Compiler: eine Grammatikregel
# einzuhaengen ist nur dann richtig, wenn der Uebersetzer die Stelle auch
# annimmt. Beide Seiten messen (CLAUDE.md): die Querverweispruefung allein
# waere auch von einer frei erfundenen Einhaengestelle erfuellt.

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LYXC="${LYXC:-$ROOT/lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
PASS=0; FAIL=0

ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1: $2"; FAIL=$((FAIL+1)); }

# --- Teil 1: Struktur von docs/ebnf.md ------------------------------------------
# Startregeln und Regeln, die absichtlich nur beschreibend dastehen, stehen in
# AUSNAHMEN. Wer hier etwas eintraegt, nennt den Grund -- eine stillschweigend
# gewachsene Ausnahmeliste macht die Pruefung wieder wertlos (CLAUDE.md).
python3 - "$ROOT/docs/ebnf.md" > "$TMP/struktur.txt" <<'PY'
import re, sys
src = open(sys.argv[1], encoding='utf-8').read().splitlines()
AUSNAHMEN = {'Program'}                      # Startregel: niemand referenziert sie

bloecke, cur, start = [], None, 0
for i, l in enumerate(src, 1):
    if l.strip() == '```ebnf':
        cur, start = [], i
    elif l.strip() == '```' and cur is not None:
        bloecke.append((start, cur)); cur = None
    elif cur is not None:
        cur.append((i, l))

befunde = []
defs, refs = {}, {}
for start, blk in bloecke:
    tiefe = 0
    for ln, l in blk:
        pos = 0
        while pos < len(l):
            o, c = l.find('(*', pos), l.find('*)', pos)
            if o == -1 and c == -1:
                break
            if o != -1 and (c == -1 or o < c):
                if tiefe > 0:
                    befunde.append("SCHACHTELUNG Zeile %d: `(*` im Kommentar -- "
                                   "ISO-EBNF-Kommentare schachteln nicht, der "
                                   "aeussere endet am ersten `*)`" % ln)
                tiefe += 1; pos = o + 2
            else:
                tiefe -= 1; pos = c + 2
                if tiefe < 0:
                    befunde.append("ZUVIEL-ZU Zeile %d: `*)` ohne offenen Kommentar" % ln)
                    tiefe = 0
    if tiefe != 0:
        befunde.append("KLAMMER Block ab Zeile %d: Kommentartiefe %+d am Blockende" % (start, tiefe))

    text = '\n'.join(l for _, l in blk)
    nummer = {}
    pos = 0
    for ln, l in blk:
        nummer[pos] = ln; pos += len(l) + 1
    def zeile(off):
        k = max((p for p in nummer if p <= off), default=0)
        return nummer[k]
    # Kommentare, Zeichenketten und ?...?-Platzhalter tragen keine Namen.
    # REIHENFOLGE: erst Zeichenketten, dann die ?...?-Platzhalter. Umgekehrt
    # paart `"?"` (in PipeArgList) mit dem naechsten `?` irgendwo spaeter und
    # loescht alles dazwischen -- in der ersten Fassung dieses Pruefers
    # verschwand so die Definition von NullCoalesceExpr, und der Pruefer
    # meldete sie als undefiniert. Werkzeug vor der Diagnose pruefen.
    sauber = re.sub(r'\(\*.*?\*\)', lambda m: ' ' * len(m.group(0)), text, flags=re.S)
    sauber = re.sub(r'"[^"\n]*"|\'[^\'\n]*\'', lambda m: ' ' * len(m.group(0)), sauber)
    sauber = re.sub(r'\?[^?\n]*\?', lambda m: ' ' * len(m.group(0)), sauber)
    for m in re.finditer(r'(?m)^([A-Za-z_][A-Za-z0-9_]*)\s*=', sauber):
        defs.setdefault(m.group(1), []).append(zeile(m.start()))
    for m in re.finditer(r'(?m)^([A-Za-z_][A-Za-z0-9_]*)\s*=(.*?)(?=^[A-Za-z_][A-Za-z0-9_]*\s*=|\Z)',
                         sauber, flags=re.S):
        for r in re.finditer(r'[A-Za-z_][A-Za-z0-9_]*', m.group(2)):
            if r.group(0) not in ('EOF',):
                refs.setdefault(r.group(0), []).append(zeile(m.start() + len(m.group(1)) + 1 + r.start()))

for n, zs in sorted(defs.items()):
    if len(zs) > 1:
        befunde.append("DOPPELT %s: Zeilen %s" % (n, ', '.join(map(str, zs))))
for n, zs in sorted(refs.items()):
    if n not in defs:
        befunde.append("UNDEFINIERT %s: referenziert in Zeile %s" % (n, zs[0]))
for n, zs in sorted(defs.items()):
    if n not in refs and n not in AUSNAHMEN:
        befunde.append("NICHT EINGEHAENGT %s: definiert in Zeile %d, von keiner Regel referenziert" % (n, zs[0]))

print("REGELN %d" % len(defs))
for b in befunde:
    print(b)
PY
anz="$(grep -c '^' "$TMP/struktur.txt")"
regeln="$(sed -n '1s/^REGELN //p' "$TMP/struktur.txt")"
if [ "$anz" -eq 1 ]; then
  ok "querverweise ($regeln Regeln, kein Befund)"
else
  no "querverweise" "$(tail -n +2 "$TMP/struktur.txt" | tr '\n' '; ')"
fi

# #2932 ausdruecklich: DisposeExpr muss als Regel ankommen, nicht als Prosa.
if grep -q 'NICHT EINGEHAENGT DisposeExpr\|UNDEFINIERT DisposeExpr' "$TMP/struktur.txt"; then
  no "2932-disposeexpr" "DisposeExpr liegt wieder im Kommentar"
else
  ok "2932-disposeexpr"
fi

# Die Falle aus #2932 selbst: ein `*` unmittelbar vor `)` in Kommentarprosa
# schliesst den Kommentar. Nach Zielnamen wie arm-cm*/esp32* gehoert kein `)`.
if grep -n '(\*' -A0 "$ROOT/docs/ebnf.md" >/dev/null && grep -nE '[A-Za-z0-9_-]\*\)' "$ROOT/docs/ebnf.md" \
     | grep -vE '^\s*[0-9]+:\s*\*\)' | grep -q .; then
  no "2932-sternfalle" "$(grep -nE '[A-Za-z0-9_-]\*\)' "$ROOT/docs/ebnf.md" | head -3 | tr '\n' '; ')"
else
  ok "2932-sternfalle"
fi

# --- Teil 2: die drei Einhaengestellen aus #2935 am Compiler ---------------
lauf() { # name, quelltext, erwarteter rc
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP/c"
  if ! "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" >"$TMP/c.log" 2>&1; then
    no "$1" "uebersetzt nicht: $(tail -1 "$TMP/c.log")"; return
  fi
  timeout 20 "$TMP/c"; rc=$?
  if [ "$rc" -ge 128 ]; then no "$1" "ABSTURZ (rc=$rc)"; return; fi
  if [ "$rc" = "$3" ]; then ok "$1"; else no "$1" "rc=$rc erwartet $3"; fi
}

abgewiesen() { # name, quelltext
  printf '%s\n' "$2" > "$TMP/c.lyx"; rm -f "$TMP/c"
  if "$LYXC" --std-path="$ROOT" "$TMP/c.lyx" -o "$TMP/c" >"$TMP/c.log" 2>&1; then
    no "$1" "uebersetzt, obwohl die Grammatik die Stelle nicht vorsieht"
  else
    ok "$1"
  fi
}

# CpuDirective: Directive steht in TopDecl UND in Statement -- beide Stellen
# nimmt der Uebersetzer an. Der zweite Fall ist der, der die Einhaengung an
# `Directive` (statt an FuncAttr) rechtfertigt.
lauf "2935-cpu-modulebene" '@cpu(avx2)
fn main(): int64 { return 0; }' 0
lauf "2935-cpu-im-rumpf" 'fn main(): int64 { @cpu(avx2) return 7; }' 7

# ModuleDocAttr: vor `unit` und zwischen den Deklarationen.
lauf "2935-moduldoc-vor-unit" '@description("Testmodul")
@author("A")
unit mdoc;
fn main(): int64 { return 0; }' 0
lauf "2935-moduldoc-nach-unit" 'unit mdoc2;
@description("nach unit")
fn main(): int64 { return 0; }' 0

# TupleVarDecl: GENAU zwei Namen, jede VarKind, `_` erlaubt. Die geloeschte
# Regel TupleUnpackStmt sagte "var" und beliebig viele Namen -- beides falsch,
# darum steht die Gegenprobe mit drei Namen daneben.
lauf "2935-tupel-var" 'fn zwei(): (int64, int64) { return (1, 2); }
fn main(): int64 { var a, b := zwei(); return a + b; }' 3
lauf "2935-tupel-let" 'fn zwei(): (int64, int64) { return (1, 2); }
fn main(): int64 { let a, b := zwei(); return a + b; }' 3
lauf "2935-tupel-co" 'fn zwei(): (int64, int64) { return (1, 2); }
fn main(): int64 { co a, b := zwei(); return a + b; }' 3
lauf "2935-tupel-unterstrich" 'fn zwei(): (int64, int64) { return (1, 2); }
fn main(): int64 { var a, _ := zwei(); return a; }' 1
abgewiesen "2935-tupel-drei-namen" 'fn zwei(): (int64, int64) { return (1, 2); }
fn main(): int64 { var a, b, c := zwei(); return a; }'

echo "---"
echo "PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
