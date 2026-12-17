#!/bin/bash
# #3424: Rest-Punkte aus #3377/#3381, Wirkung gemessen:
#  - PdfFinalizeFont (Teilsatz) stuerzte ab; jetzt entsteht ein Teilsatz, der Text bleibt lesbar
#    und ist kleiner als die volle Einbettung; zweiter Aufruf gibt den alten Teilsatz frei
#  - yaml: Alias auf Flow-Anker in einer frueheren Zeile und Alias als Wert von GetArray/GetObject/
#    GetArrayLen; Alias ohne Anker bleibt laut abgewiesen; expliziter Schluessel "? k" mit ": v"
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
REPO=$(pwd)
D="$REPO/tests/std_reste_3424"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000

# --- yaml ---
"$LYXC" --std-path="$REPO" "$D/yaml_alias.lyx" -o "$T/yaml_alias" > "$T/yaml.clog" 2>&1 \
    || { pr no "yaml_alias uebersetzt nicht: $(grep -m1 -i error "$T/yaml.clog")"; }
if [ -x "$T/yaml_alias" ]; then
    got=$( (timeout 60 "$T/yaml_alias") 2>/dev/null )
    exp='b_len=2
b1=2
other_y=2
other_x=1
y=7
d=5
v=hello, world
bad=-1'
    [ "$got" = "$exp" ] && pr ok "yaml_alias: Alias = Wert des Flow-Ankers (Folge, Abbildung, Pfad, Anker in frueherer Zeile)" \
        || pr no "yaml_alias weicht ab: $(echo "$got" | tr '\n' '|')"
fi

"$LYXC" --std-path="$REPO" "$D/yaml_komplex.lyx" -o "$T/yaml_komplex" > "$T/komplex.clog" 2>&1 \
    || pr no "yaml_komplex uebersetzt nicht: $(grep -m1 -i error "$T/komplex.clog")"
if [ -x "$T/yaml_komplex" ]; then
    got=$( (timeout 60 "$T/yaml_komplex") 2>/dev/null )
    exp='k1=v1
k1x=v2
sp=v3
z=3
n.in=nv
ohne=MISS
keys=7
<k1>
<z>
<k1x>
<sp>
<n>
<fehlt_wert>
<ohne>
keys=1
<in>'
    [ "$got" = "$exp" ] && pr ok "yaml_komplex: \"? k\" mit Wert in der Folgezeile (Blatt, verschachtelt, Nachbarschluessel; GetKeys ohne Wertzeile)" \
        || pr no "yaml_komplex weicht ab: $(echo "$got" | tr '\n' '|')"
fi

# --- PdfFinalizeFont ---
FONT=/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf
if [ ! -f "$FONT" ]; then echo "SKIP keine DejaVuSans.ttf am Host"
elif ! command -v pdftotext >/dev/null 2>&1; then echo "SKIP pdftotext fehlt"
else
    "$LYXC" --std-path="$REPO" "$D/pdf_subset.lyx" -o "$T/pdf_subset" > "$T/pdf.clog" 2>&1 \
        || pr no "pdf_subset uebersetzt nicht: $(grep -m1 -i error "$T/pdf.clog")"
    if [ -x "$T/pdf_subset" ]; then
        for m in 0 1 2; do
            out=$( (timeout 60 "$T/pdf_subset" "$FONT" "$T/s$m.pdf" $m) 2>&1 ); rc=$?
            [ $rc -eq 0 ] && [ "$out" = "save=0" ] && pr ok "PdfFinalizeFont modus $m: Lauf ohne Absturz (rc 0, save=0)" \
                || pr no "PdfFinalizeFont modus $m: rc=$rc $out"
        done
        # Wirkung am Bild (poppler rendert): Teilsatz und volle Einbettung ergeben dieselben Pixel; ein
        # kaputter Teilsatz laesst poppler auf eine Ersatzschrift ausweichen. Dazu darf nicht leer sein.
        if command -v pdftoppm >/dev/null 2>&1 && command -v convert >/dev/null 2>&1; then
            for m in 0 1 2; do pdftoppm -r 72 -gray -png "$T/s$m.pdf" "$T/r$m" 2>/dev/null; done
            if cmp -s "$T/r0-1.png" "$T/r1-1.png" && cmp -s "$T/r0-1.png" "$T/r2-1.png"; then
                ink=$(convert "$T/r0-1.png" -format '%[fx:mean]' info: 2>/dev/null)
                [ "$(echo "$ink < 0.9999" | bc 2>/dev/null || echo 0)" = 1 ] && pr ok "Teilsatz: Bild wie volle Einbettung, Text gezeichnet (Mittelwert $ink), auch nach zweitem Aufruf" \
                    || pr no "Teilsatz: Seite leer (Mittelwert $ink)"
            else pr no "Teilsatz: Bild weicht von voller Einbettung ab"; fi
        else echo "SKIP pdftoppm/convert fehlt (Bildvergleich)"; fi
        s0=$(stat -c %s "$T/s0.pdf" 2>/dev/null); s1=$(stat -c %s "$T/s1.pdf" 2>/dev/null)
        [ -n "$s0" ] && [ -n "$s1" ] && [ "$s1" -lt "$s0" ] && pr ok "Teilsatz wirkt: $s1 Byte statt $s0 bei voller Einbettung" \
            || pr no "Teilsatz wirkt nicht ($s1 gegen $s0)"
    fi
fi
echo "--- $PASS PASS, $FAIL FAIL"; [ "$FAIL" -eq 0 ]
