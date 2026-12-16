#!/bin/bash
# #3346: Lesen der Datenformate (yaml, json, xml) — Wert gemessen, nicht nur Vorhandensein.
#  - yaml GetArray/GetObject: Folge und Abbildung als Unterdokument (auch ohne Einrueckung
#    unter dem Schluessel); fehlender Pfad 0; Flow-Stil, Skalar, Folge-als-Abbildung und
#    umgekehrt liefern YAML_FEHLER (-1); ein Fehlerwert als Dokument bricht laut ab.
#    Rundlauf ueber SetString -> GetObject.
#  - json parseValue: Objekt liegt verbatim im Puffer (Rundlauf mit serializeValue),
#    ungueltiges Objekt -> JSON_INVALID.
#  - xml GetRootAttribute: Attribut des Wurzelelements, exakter Name (kein Praefix),
#    fehlend -1, leer 0, Entities, Puffergrenze -2; Rundlauf ueber EscapeAttribute und
#    ueber WriteElement.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
REPO=$(pwd)
D="$REPO/tests/formate_3346"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000

# Jedes Programm des Verzeichnisses muss in dieser Liste stehen und einen Fall haben.
PROGRAMME="yaml.lyx yaml_flow.lyx yaml_map_als_folge.lyx yaml_fehlerwert.lyx json.lyx xml.lyx"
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

# --- yaml: Folge und Abbildung ------------------------------------------------------
lauf yaml 'len=3
i0=a
i1=b
i2=c
i3=MISS
folge2=1
ohne_len=2 ohne_typ=5 ohne_i1=u2 nach=y
k=v
deep=w
zz=MISS
nil_obj=0
nil_arr=0
nil_arr2=0
rt=v2'

# --- yaml: Fehlerwert statt stiller Leere ------------------------------------------
lauf yaml_flow 'flow=-1'
lauf yaml_map_als_folge 'map_als_folge=-1'

# Fehlerwert als Dokument: laut abbrechen (rc != 0, Meldung), nichts danach ausgeben.
"$LYXC" --std-path="$REPO" "$D/yaml_fehlerwert.lyx" -o "$T/yaml_fehlerwert" > "$T/fw.clog" 2>&1 \
    || { pr no "yaml_fehlerwert uebersetzt nicht"; }
out=$( (timeout 60 "$T/yaml_fehlerwert") 2>"$T/fw.err" ); rc=$?
if [ "$rc" -ne 0 ] && [ "$out" = "vor_missbrauch " ] && grep -q "Fehlerwert YAML_FEHLER als Dokument" "$T/fw.err"; then
    pr ok "yaml_fehlerwert: Fehlerwert als Dokument bricht laut ab (rc=$rc, nichts danach)"
else
    pr no "yaml_fehlerwert: rc=$rc, Ausgabe '$out', Meldung: $(head -c 120 "$T/fw.err")"
fi

# --- json: Objekt im Puffer, Rundlauf, ungueltig -------------------------------------
lauf json 'rc=5 dest={"a":1}
back={"a":1}
rc2=5 dest2={ "x" : [1, 2] }
rc3=-1 dest3_len=0'

# --- xml: Attribut des Wurzelelements -------------------------------------------------
lauf xml 'selfclose=1:1
exakt_neben_praefix=1:1
nur_praefix=-1:
leer=0:
spaces_single=3:x&y
prolog_entities=3:<">
unbekannte_entity=-3:
mit_inhalt=1:1
fehlt_mit_inhalt=-1:
kind_nicht_lesbar=-1:
klein=-2
rundlauf=6:<"&'"'"'x>
schreiber=6:<"&'"'"'x>'

echo "SUMMARY PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
