#!/bin/bash
# #3381: Reste der Std-Bibliothek, Wirkung gemessen (nicht der Rueckgabewert allein):
#  - xml WriteElement maskiert Text selbst (& < >), das Erzeugnis ist wieder lesbar
#  - yaml Flow: Kommentare in Klammern, Anker/Alias/Tags, Pfade in Flow-Abbildungen
#  - svg SvgFe*: `flt` muss der offene Filter sein, sonst -1 und nichts geschrieben
#  - cf cfExtractValue loest JSON-Escapes auf (inkl. \uXXXX, Ersatzpaare)
#  - gcp ID-Token: signierte Behauptung mit target_audience (Signatur unabhaengig mit Python
#    geprueft), Metadatenpfad prozentkodiert, id_token-Antwort
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
REPO=$(pwd)
D="$REPO/tests/std_reste_3381"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000

PROGRAMME="yaml_flow.lyx xml_text.lyx svg_fe.lyx cloud.lyx"
for f in "$D"/*.lyx; do
    case " $PROGRAMME " in *" $(basename "$f") "*) ;; *) pr no "Programm $(basename "$f") ohne Fall" ;; esac
done

bau() {  # name -> $T/name
    "$LYXC" --std-path="$REPO" "$D/$1.lyx" -o "$T/$1" > "$T/$1.clog" 2>&1 \
        || { pr no "$1 uebersetzt nicht: $(grep -m1 -i 'error' "$T/$1.clog")"; return 1; }
}
lauf() {  # name, erwartete Ausgabe, [Argumente]
    local name="$1" exp="$2"; shift 2
    bau "$name" || return
    local got
    got=$( (timeout 60 "$T/$name" "$@") 2>/dev/null )
    if [ "$got" = "$exp" ]; then pr ok "$name: $(echo "$got" | wc -l) Zeilen gegen Erwartung"
    else pr no "$name weicht ab: $(echo "$got" | tr '\n' '|')"; fi
}

lauf yaml_flow 'a=1
b=1
c=5
d0=1
d1=1
d2=7
ek=v
ej=v
h_len=2
h0=a
h1=b
k0=1
k2=c
m.s=1
m.t.1=5
m.u.w=deep
m.t_len=2
has_m.t=1
has_m.x=0
m.x=MISS
bad_alias=-1
bad_klammer=-1'

lauf xml_text 'rc=27
<e>a&lt;b &amp; c&gt;d</e>
gueltig=1
<?xml version="1.0" encoding="UTF-8"?>
<r>x &amp; y &lt; z</r>'

SVG_ERW='ohne_filter=-1
offen_blur=0
falsche_kennung=-1
offen_offset=0
offen_composite=0
nach_end=-1
alte_kennung=-1
neue_kennung=0'
bau svg_fe && {
    got=$( (timeout 60 "$T/svg_fe") 2>/dev/null )
    [ "$(echo "$got" | head -8)" = "$SVG_ERW" ] && pr ok "svg_fe: Rueckgaben" || pr no "svg_fe Rueckgaben: $(echo "$got" | head -8 | tr '\n' '|')"
    n=$(echo "$got" | grep -c '<fe')
    [ "$n" = 4 ] && pr ok "svg_fe: genau 4 fe-Elemente im Erzeugnis (abgewiesene schreiben nichts)" || pr no "svg_fe: $n fe-Elemente"
    echo "$got" | grep -q 'stdDeviation="3 3"' && ! echo "$got" | grep -q 'stdDeviation="8 8"' && pr ok "svg_fe: Blur 3 steht, abgewiesener Blur 8 nicht" || pr no "svg_fe: Blurwerte"
    echo "$got" | grep -q 'dx="4" dy="5"' && ! echo "$got" | grep -q 'dx="9"' && pr ok "svg_fe: Offset 4/5 steht, abgewiesener 9 nicht" || pr no "svg_fe: Offsetwerte"
}

# --- cf JSON-Escapes: Bytes gegen Erwartung (UTF-8 aus \u-Folgen) ---
bau cloud && {
    "$T/cloud" 1 > "$T/cf.out" 2>/dev/null
    printf 'a=[x\ny\t"q" \\ / \xc3\xa4\xe2\x82\xac\xf0\x9f\x98\x80!]\nalen=22\nb=[\\u0000z]\nc=[["\\n"]]\ndlen=4\n' > "$T/cf.exp"
    cmp -s "$T/cf.out" "$T/cf.exp" && pr ok "cfExtractValue: Escapes aufgeloest, \\u0000/Arrays roh, lonesome Ersatzzeichen -> U+FFFD" || pr no "cfExtractValue: $(od -c "$T/cf.out" | head -5)"

    # --- gcp ID-Token ---
    if python3 -c 'import cryptography' 2>/dev/null; then
        python3 -I - "$T" <<'PY'
import json, sys
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives import serialization
t = sys.argv[1]
k = rsa.generate_private_key(65537, 2048)
pem = k.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()).decode()
json.dump({"project_id": "p", "client_email": "sa@p.iam.gserviceaccount.com",
           "token_uri": "https://oauth2.googleapis.com/token", "private_key": pem}, open(t + "/sa.json", "w"))
open(t + "/pub.pem", "wb").write(k.public_key().public_bytes(serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo))
PY
        "$T/cloud" 2 "$T/sa.json" > "$T/jwt.out" 2>/dev/null
        python3 -I - "$T" <<'PY' && pr ok "ID-Token-Behauptung: RS256-Signatur gueltig, target_audience gesetzt, scope fehlt; Zugriffstoken-Behauptung unveraendert (scope, kein target_audience)" || pr no "ID-Token-Behauptung (Python-Pruefer)"
import base64, json, sys
from cryptography.hazmat.primitives.asymmetric import padding
from cryptography.hazmat.primitives import hashes, serialization
t = sys.argv[1]
pub = serialization.load_pem_public_key(open(t + "/pub.pem", "rb").read())
lines = open(t + "/jwt.out").read().split("\n")
def dec(s): return base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))
def pruefe(tok):
    h, p, s = tok.split(".")
    pub.verify(dec(s), (h + "." + p).encode(), padding.PKCS1v15(), hashes.SHA256())
    return json.loads(dec(p))
idc = pruefe(lines[0]); ac = pruefe(lines[1])
assert idc["target_audience"] == "https://svc-abc.a.run.app" and "scope" not in idc, idc
assert idc["iss"] == idc["sub"] == "sa@p.iam.gserviceaccount.com" and idc["aud"] == "https://oauth2.googleapis.com/token", idc
assert idc["exp"] - idc["iat"] == 3600, idc
assert ac["scope"].endswith("cloud-platform") and "target_audience" not in ac, ac
PY
    else
        echo "SKIP ID-Token-Signatur: python3-cryptography fehlt"
    fi
    "$T/cloud" 3 > "$T/m.out" 2>/dev/null
    [ "$(cat "$T/m.out")" = '/computeMetadata/v1/instance/service-accounts/default/identity?audience=https%3A%2F%2Fsvc-abc.a.run.app%2Fx%3Fy%3D1
id=eyJh.eyJi.sig
ohne=0' ] && pr ok "ID-Token: Metadatenpfad prozentkodiert, id_token gelesen, Antwort ohne id_token -> kein Token" || pr no "ID-Token Metadaten/Antwort: $(cat "$T/m.out" | tr '\n' '|')"
}

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ]
