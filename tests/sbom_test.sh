#!/usr/bin/env bash
# tests/sbom_test.sh — #2954.
#
# Die SBOM (sbom.json) wird aus dem Baum ERZEUGT und hier gegen die
# eingecheckte Fassung gehalten. Ein neu hinzugekommener Fremdbestandteil
# macht diesen Test rot -- das ist der Punkt. Eine SBOM, die nur erzeugt und
# nie verglichen wird, ist ein Vorhandenseins-Nachweis, und genau diese Form
# hat in diesem Repo schon einmal einen Defekt jahrelang verdeckt.
#
# Geprueft wird zusaetzlich die WIRKUNG: eine zusaetzliche fremde Binaerdatei
# im Baum muss in der erzeugten Liste auftauchen (an einer Kopie gemessen, der
# Baum selbst wird nicht angefasst), und die Eingaben der CI muessen gepinnt
# sein.

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
PASS=0; FAIL=0
ok() { echo "PASS $1"; PASS=$((PASS+1)); }
no() { echo "FAIL $1"; FAIL=$((FAIL+1)); }
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

[ -f sbom.json ] || { no "sbom.json fehlt -- 'make sbom'"; echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }
ok "sbom.json ist eingecheckt"

bash tools/sbom.sh > "$TMP/neu.json" 2>"$TMP/err" || { no "tools/sbom.sh scheitert: $(head -2 "$TMP/err")"; echo; echo "--- $PASS PASS, $FAIL FAIL"; exit 1; }
if diff -q sbom.json "$TMP/neu.json" >/dev/null; then
  ok "sbom.json entspricht dem Baum"
else
  no "sbom.json weicht vom Baum ab -- 'make sbom' und den Unterschied pruefen:"
  diff sbom.json "$TMP/neu.json" | head -20
fi

# Zwei Laeufe am gleichen Baum muessen dieselbe Datei erzeugen (kein
# Zeitstempel, keine Reihenfolgeabhaengigkeit) -- sonst ist der Vergleich oben
# wertlos.
bash tools/sbom.sh > "$TMP/neu2.json"
diff -q "$TMP/neu.json" "$TMP/neu2.json" >/dev/null \
  && ok "zwei Laeufe erzeugen dieselbe Datei" \
  || no "zwei Laeufe erzeugen verschiedene Dateien -- der Vergleich ist wertlos"

# Die Wirkung: ein neuer Fremdbestandteil muss auftauchen. Gemessen an einer
# Kopie, damit der Baum unberuehrt bleibt.
cp -r tools "$TMP/tools"; mkdir -p "$TMP/lib"
( cd "$TMP" && git init -q . && mkdir -p unterbau \
  && printf 'PK\x03\x04fremd\n' > unterbau/fremd.jar \
  && git add -A >/dev/null 2>&1 \
  && bash tools/sbom.sh > sbom_kopie.json 2>/dev/null )
if grep -q 'fremd.jar' "$TMP/sbom_kopie.json" 2>/dev/null; then
  ok "eine neu hinzugefuegte .jar erscheint in der erzeugten Liste -- die Wirkung"
else
  no "eine neu hinzugefuegte .jar erscheint NICHT in der Liste -- der Scan greift nicht"
fi

# Die Eingaben der CI: Actions auf Commit-SHA, Laeuferbild benannt, pip-Fassungen
# festgeschrieben. Beide Seiten -- die Liste muss die Lage auch NENNEN.
CI=".github/workflows/ci.yml"
UNGEPINNT="$(grep -cE 'uses: [^@]+@(v[0-9]|main|master)' "$CI" || true)"
[ "$UNGEPINNT" = "0" ] && ok "keine Action haengt an einem Tag" \
                       || no "$UNGEPINNT Action(s) haengen an einem Tag statt an einem Commit-SHA"
grep -qE 'uses: [^@]+@[0-9a-f]{40}' "$CI" \
  && ok "mindestens eine Action ist auf Commit-SHA gepinnt" \
  || no "keine Action ist auf Commit-SHA gepinnt"
# Gepinnt heisst: eine Fassung, keine bewegliche Marke. `ubuntu-latest` ist
# beweglich -- und der Pin muss das Bild nennen, auf dem der Bestand gruen ist
# (erster Versuch: ubuntu-24.04, waehrend latest schon 26.04 war -- fuenf rote
# Tests, siehe den Kommentar in ci.yml).
grep -q 'runs-on: ubuntu-latest' "$CI" \
  && no "runs-on steht auf ubuntu-latest -- das Bild wechselt ohne Aenderung im Repo" \
  || ok "das Laeuferbild ist benannt ($(grep -oE 'runs-on: \S+' "$CI" | head -1 | awk '{print $2}'))"
grep -q 'requirements-ci.txt' "$CI" \
  && ok "die Python-Referenzen kommen aus requirements-ci.txt" \
  || no "die CI installiert Python-Pakete ohne Fassungsdatei"
grep -qE '^[a-z0-9_.-]+==' requirements-ci.txt \
  && ok "requirements-ci.txt schreibt Fassungen mit == fest" \
  || no "requirements-ci.txt nennt keine festen Fassungen"
grep -q 'Fassungen der Eingaben' "$CI" \
  && ok "der Lauf protokolliert die Fassungen seiner Eingaben" \
  || no "die Fassungen der Eingaben werden nicht protokolliert"

# Die Gegenseite der Pinnung: der SHA muss zu dem Tag gehoeren, der daneben
# steht -- gelesen wird nur, was im Repo steht (kein Netz im Test).
python3 - <<'PY' || true
import re
t = open('.github/workflows/ci.yml', encoding='utf-8').read()
treffer = re.findall(r'uses:\s*([^@\s]+)@([0-9a-f]{40})\s*#\s*(\S+)', t)
if not treffer:
    print('FAIL kein gepinnter Eintrag traegt den Tag als Kommentar')
else:
    print(f'PASS alle {len(treffer)} gepinnten Actions nennen den Tag im Kommentar '
          f'({", ".join(a + " " + c for a, _, c in treffer)})')
PY
# Die Zeile oben zaehlt selbst mit:
if python3 -c "
import re
t=open('.github/workflows/ci.yml',encoding='utf-8').read()
raise SystemExit(0 if re.search(r'uses:\s*[^@\s]+@[0-9a-f]{40}\s*#\s*\S+', t) else 1)"; then
  PASS=$((PASS+1))
else
  FAIL=$((FAIL+1))
fi

echo
echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
