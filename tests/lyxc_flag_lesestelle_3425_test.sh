#!/usr/bin/env bash
# tests/lyxc_flag_lesestelle_3425_test.sh — #3425: jedes Feld von CompilerConfig (src/lyxc.lyx)
# hat eine LESESTELLE. Ein Flag, das die Kommandozeile setzt und das niemand liest, ist eine
# Option ohne Wirkung -- wer sie angibt, glaubt an ein Verhalten, das es nicht gibt.
# Gezaehlt wird jedes Vorkommen `self.<feld>` / `cfg.<feld>` / `<name>.<feld>` in src/ (Kommentare
# entfernt), das KEIN Zuweisungsziel (`... :=`) ist. Felder ohne Lesestelle stehen mit Grund in
# tests/lyxc-flag-ohne-lesestelle.txt; ein Eintrag, der inzwischen eine Lesestelle hat, ist rot
# (streichen), ein neues Feld ohne Lesestelle auch.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LISTE="$ROOT/tests/lyxc-flag-ohne-lesestelle.txt"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
python3 -I - "$ROOT" "$LISTE" > "$TMP/ohne.txt" <<'PY'
import re, sys, glob
root, _ = sys.argv[1], sys.argv[2]
src = open(root + "/src/lyxc.lyx").read()
m = re.search(r"pub type CompilerConfig = class \{(.*?)\n  // ---|pub type CompilerConfig = class \{(.*?)\n\s*(?:pub )?fn ", src, re.S)
body = m.group(1) or m.group(2)
felder = []
for l in body.split("\n"):
    l = re.sub(r"//.*", "", l)
    mm = re.match(r"\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*[A-Za-z_\[\]0-9]+\s*;", l)
    if mm: felder.append(mm.group(1))
assert len(felder) >= 100, "Feldliste nicht gelesen: %d" % len(felder)
text = ""
for f in glob.glob(root + "/src/**/*.lyx", recursive=True):
    text += re.sub(r"//[^\n]*", "", open(f).read()) + "\n"
for f in sorted(set(felder)):
    # Lesestelle: .feld, danach KEIN `:=` (Zuweisung); `+=` etc. zaehlen als Schreiben
    n = 0
    for mm in re.finditer(r"\.%s\b(?!\s*\()" % re.escape(f), text):
        rest = text[mm.end():mm.end() + 6].lstrip()
        if rest.startswith(":=") or rest[:2] in ("+=", "-=", "*=") : continue
        n += 1
    if n == 0: print(f)
PY
grep -vE '^\s*(#|$)' "$LISTE" | awk '{print $1}' | sort > "$TMP/liste.txt"
sort "$TMP/ohne.txt" > "$TMP/ohne.s"
PASS=0; FAIL=0
neu=$(comm -13 "$TMP/liste.txt" "$TMP/ohne.s" | tr '\n' ' ')
if [ -z "$neu" ]; then echo "PASS jedes CompilerConfig-Feld hat eine Lesestelle oder steht mit Grund in der Liste"; PASS=1; else echo "FAIL Felder ohne Lesestelle: $neu"; FAIL=1; fi
alt=$(comm -23 "$TMP/liste.txt" "$TMP/ohne.s" | tr '\n' ' ')
if [ -z "$alt" ]; then echo "PASS jeder Listeneintrag ist weiterhin ohne Lesestelle"; else echo "FAIL Eintraege mit inzwischen vorhandener Lesestelle (streichen): $alt"; FAIL=$((FAIL+1)); fi
echo "Felder ohne Lesestelle: $(wc -l < "$TMP/ohne.s")"
[ "$FAIL" -eq 0 ]
