#!/usr/bin/env bash
# #3085: Knoten-IDs des Parsers gegen die Namenstabelle des AST-Exporters.
#
# Zwei Befunde lagen zugrunde:
#   1. src/parser.lyx vergab zwei IDs DOPPELT (75 = NK_PATTERN_ENUM +
#      NK_EXTERN_DATA, 131 = NK_PATTERN_RANGE + NK_ASM_OPERAND). Getragen hat
#      das nur, weil die Kontexte getrennt sind; im AST-Export, wo allein die
#      ID ankommt, erschien ein `extern "asm" name: Type;` als Enum-Pattern --
#      still falsch benannt.
#   2. AjKindName in src/backend/ast_json.lyx endete bei ID 116, der Parser
#      vergibt bis 139. Elf Knotenarten erschienen als NK_UNKNOWN.
#   3. Dazu (beim Messen gefunden): src/ir_lower.lyx fuehrte sechzehn
#      unbenutzte NK_-Konstanten mit den Werten 110-125, von denen 110-116 im
#      Parser an andere Knotenarten vergeben sind.
#
# Dieser Test prueft die drei Aufzaehlungen GEGENEINANDER, nicht einzelne
# Namen: ein Test auf "AjKindName(2) == NK_FUNC_DECL" waere auch vor dem Fix
# gruen gewesen, denn die Luecke lag am oberen Ende der Kette.
#
# Gegenseite: eine ID, die der Parser NICHT vergibt, muss weiterhin
# NK_UNKNOWN liefern -- der Default darf nicht verschwinden, er ist das, was
# die naechste Luecke sichtbar macht.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PASS=0; FAIL=0
ok()  { echo "PASS $1"; PASS=$((PASS+1)); }
nok() { echo "FAIL $1${2:+: $2}"; FAIL=$((FAIL+1)); }

echo "--- AST-Knotennamen gegen die Parser-IDs (#3085) ---"

PY=$(command -v python3 || true)
if [ -z "$PY" ]; then
  echo "SKIP python3 fehlt -- der Abgleich liest drei Quelldateien"   # #1933
  exit 0
fi

while IFS=$'\t' read -r art text detail; do
  case "$art" in
    OK)  ok  "$text" ;;
    NOK) nok "$text" "${detail:-}" ;;
  esac
done < <("$PY" - "$ROOT" <<'PYEOF'
import re, sys, os
root = sys.argv[1]
# Zweiter Durchgang: dieselbe Logik, Ausgabe maschinenlesbar fuer die Zaehlung.
def lies_con(pfad, praefix):
    tab = {}
    with open(pfad, encoding='utf-8') as f:
        for zeile in f:
            m = re.match(r'\s*(?:pub )?con (' + praefix + r'\w+):\s*int64\s*:=\s*(\d+)', zeile)
            if m: tab.setdefault(m.group(1), int(m.group(2)))
    return tab
parser = lies_con(os.path.join(root,'src/parser.lyx'),'NK_')
sema   = lies_con(os.path.join(root,'src/sema.lyx'),'SNK_')
irlow  = lies_con(os.path.join(root,'src/ir_lower.lyx'),'NK_')
aj={}
with open(os.path.join(root,'src/backend/ast_json.lyx'),encoding='utf-8') as f:
    inhalt=f.read()
for m in re.finditer(r'if k == (\d+)\s*\{ return "(NK_\w+)"c; \}', inhalt):
    aj[int(m.group(1))]=m.group(2)
raus=[]
def p(ok,text,detail=''):
    raus.append(('OK' if ok else 'NOK')+'\t'+text+'\t'+detail)
p(len(parser)>=100,'die Parser-Konstanten werden gefunden (%d)'%len(parser),
  'nur %d -- Muster passt nicht mehr'%len(parser))
nach={}
for n,w in parser.items(): nach.setdefault(w,[]).append(n)
dopp={w:sorted(v) for w,v in nach.items() if len(v)>1}
p(not dopp,'keine doppelt belegte Knoten-ID in src/parser.lyx',
  '; '.join('%d = %s'%(w,' + '.join(v)) for w,v in sorted(dopp.items())))
fehlend=[ '%d (%s)'%(w,n) for n,w in sorted(parser.items(),key=lambda x:x[1])
          if n!='NK_INVALID' and w not in aj]
p(not fehlend,'jede Parser-ID hat einen Namen in AjKindName (%d IDs)'%len(aj),
  ', '.join(fehlend))
falsch=['%d: Tabelle %s, Parser %s'%(w,aj[w],n) for n,w in parser.items()
        if w in aj and aj[w]!=n]
p(not falsch,'der Name stimmt bei jeder ID mit der Konstanten ueberein','; '.join(falsch))
abw=['%s=%d gegen NK_%s=%d'%(s,sw,s[4:],parser['NK_'+s[4:]])
     for s,sw in sema.items() if 'NK_'+s[4:] in parser and parser['NK_'+s[4:]]!=sw]
p(not abw,'SNK_-Nummern in src/sema.lyx stimmen mit den NK_-Nummern ueberein (%d)'%len(sema),
  '; '.join(sorted(abw)))
belegt=set(parser.values())
ueber=['%s=%d'%(n,w) for n,w in irlow.items() if w in belegt]
p(not ueber,'keine NK_-Konstante in src/ir_lower.lyx liegt auf einer Parser-ID',
  ', '.join(sorted(ueber)))
frei=[i for i in range(140,260) if i not in belegt and i not in aj]
p(bool(frei),'Gegenprobe: ID %s ist unvergeben und faellt in den NK_UNKNOWN-Zweig'%(frei[0] if frei else '-'),
  'keine unvergebene ID gefunden')
p('return "NK_UNKNOWN"c;' in inhalt,'der NK_UNKNOWN-Default steht weiterhin am Ende der Kette',
  'Default-Zweig fehlt -- eine kuenftige Luecke waere unsichtbar')
print('\n'.join(raus))
PYEOF
)

echo "PASS: $PASS  FAIL: $FAIL"
[ "$FAIL" -eq 0 ]
