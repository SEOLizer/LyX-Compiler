#!/bin/bash
# #3346: Lesen der Datenformate (yaml, json, xml) — Wert gemessen, nicht nur Vorhandensein.
#  - yaml GetArray/GetObject: Folge und Abbildung als Unterdokument; fehlender Pfad 0;
#    Flow-Stil, Skalar am Pfad, Folge-als-Abbildung brechen LAUT ab (panic, rc != 0).
#  - json parseValue: Objekt liegt verbatim im Puffer (Rundlauf mit serializeValue),
#    ungueltiges Objekt -> JSON_INVALID.
#  - xml GetRootAttribute: Attribut des Wurzelelements, exakter Name (kein Praefix),
#    fehlend -1, leer 0, Entities, Puffergrenze -2, Rundlauf mit EscapeAttribute.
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
PROGRAMME="yaml.lyx yaml_flow.lyx yaml_map_als_folge.lyx json.lyx xml.lyx"
for f in "$D"/*.lyx; do
    case " $PROGRAMME " in *" $(basename "$f") "*) ;; *) pr no "Programm $(basename "$f") ohne Fall" ;; esac
done

# Jedes Programm uebersetzen, laufen lassen und die GANZE Ausgabe gegen die Erwartung halten.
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
k=v
deep=w
zz=MISS
nil_obj=0
nil_arr=0
nil_arr2=0'

# --- yaml: laute Abbrueche (kein stilles Leer) -----------------------------------------
for spec in "yaml_flow|Flow-Stil" "yaml_map_als_folge|GetArray auf eine Abbildung"; do
    n="${spec%%|*}"; msg="${spec#*|}"
    "$LYXC" --std-path="$REPO" "$D/$n.lyx" -o "$T/$n" > "$T/$n.clog" 2>&1 \
        || { pr no "$n uebersetzt nicht"; continue; }
    out=$( (timeout 60 "$T/$n") 2>"$T/$n.err" ); rc=$?
    if [ "$rc" -ne 0 ] && [ -z "$out" ] && grep -q "$msg" "$T/$n.err"; then
        pr ok "$n: bricht laut ab (rc=$rc, Meldung '$msg')"
    else
        pr no "$n: rc=$rc, Ausgabe '$out', Meldung: $(head -c 120 "$T/$n.err")"
    fi
done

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
rundlauf=6:<"&'"'"'x>'

echo "SUMMARY PASS=$PASS FAIL=$FAIL"
[ "$FAIL" -eq 0 ]
