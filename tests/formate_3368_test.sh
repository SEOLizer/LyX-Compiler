#!/bin/bash
# #3368: Reste aus #3346, Wert gemessen:
#  - xml GetElementAttribute: Attribut von Kindelementen (Pfad, [n]), Attrappen in Kommentar/CDATA/Attributwert
#  - xml WriteElement maskiert Attributwerte selbst (Rundlauf ueber GetRootAttribute)
#  - yaml GetKeys liest path (Block, tiefer Pfad, Flow, Fehler bei Skalar/Folge)
#  - yaml Flow-Stil wird gelesen (Folge, Abbildung, verschachtelt, mehrzeilig) und kaputter Flow laut abgewiesen
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
REPO=$(pwd)
D="$REPO/tests/formate_3368"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000

# Jedes Programm des Verzeichnisses muss in dieser Liste stehen und einen Fall haben.
PROGRAMME="xml_kind.lyx xml_write.lyx yaml_keys.lyx yaml_flow_lesen.lyx"
for f in "$D"/*.lyx; do
    case " $PROGRAMME " in *" $(basename "$f") "*) ;; *) pr no "Programm $(basename "$f") ohne Fall" ;; esac
done

# Uebersetzen, laufen lassen und die GANZE Ausgabe gegen die Erwartung halten.
lauf() {  # name, erwartete Ausgabe
    local name="$1" exp="$2"
    "$LYXC" --std-path="$REPO" "$D/$name.lyx" -o "$T/$name" > "$T/$name.clog" 2>&1 \
        || { pr no "$name uebersetzt nicht: $(grep -m1 -i 'error' "$T/$name.clog")"; return; }
    local got
    got=$( (timeout 60 "$T/$name") 2>/dev/null )
    if [ "$got" = "$exp" ]; then pr ok "$name: $(echo "$got" | wc -l) Zeilen gegen Erwartung"
    else pr no "$name weicht ab: $(echo "$got" | tr '\n' '|')"; fi
}


lauf xml_kind 'erstes=1:x
zweites=3:y&z
drittes=1:w
n2=1:2
viertes=-5:
anderer_ast=4:deep
attr_fehlt=-1:
pfad_fehlt=-5:
nur_wurzel=1:1
kein_praefixtreffer=-5:
leerer_pfad=-4:
index0=-4:
klein=-2
kommentar=1:r
cdata=1:r
gt_im_wert=1:2
leer_davor=1:1
nicht_geschlossen=-4:'

lauf xml_write 'xml=<e k="a&quot;b&lt;c&gt;&amp;d" m="x"/>
rc=8 back=a"b<c>&d
m=x'

lauf yaml_keys 'oben_null=5:name,server,list,flowmap,sc,
oben_leer=5:name,server,list,flowmap,sc,
server=3:host,port,tls,
tiefer=1:on,
fehlt=0:
skalar=-1:
folge=-1:
flow=2:p,q,'

lauf yaml_flow_lesen 'len=3
i0=a
i1=b
i2='"'"'c d'"'"'
i3=MISS
block_i0='"'"'c d'"'"'
k=v
q="w x"
n_len=2
n1=2
leer_len=0
leer_i0=MISS
leerobj_k=MISS
nest_len=2
nest0_len=2
nest1_0=3
m_len=2
m1=b
komm_len=1
komma_len=2
art_falsch1=-1
art_falsch2=-1
bad=-1
bad2=-1
bad3=-1
bad4=-1
bad5=-1
nach=z'

echo "SUMMARY PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
