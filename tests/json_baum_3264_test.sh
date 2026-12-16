#!/bin/bash
# #3264: std.json Baumparser (JsonParse und Feldzugriff), RFC 8259 strikt.
#
# Gemessen wird der WERT, nicht nur das Vorhandensein:
#  - gueltige Dokumente (y_*, 38 Stueck): kanonische Form jedes Knotens (Typ,
#    f64-Bits der Zahlen, Bytes der Strings, Schluessel in Reihenfolge) gegen
#    tests/json_baum_3264/erwartung.txt. Die Erwartung ist mit Pythons json
#    (strict: keine NaN, keine Duplikate, Zahlen als f64) einmal erzeugt und
#    eingecheckt; der Test selbst braucht Python nicht.
#  - ungueltige Dokumente (n_*, 60 Stueck): Fehlercode UND Byte-Position gegen
#    erwartung_fehler.txt. Die Position ist von Hand an mehreren Faellen
#    nachgerechnet.
#  - Grenzen: Verschachtelung 128 akzeptiert / 129 abgelehnt (Array und Objekt),
#    Eingabe 16 MiB akzeptiert / 16 MiB + 1 abgelehnt.
#  - Feldzugriff (JsonGet, JsonAt, JsonStrLen, JsonBool, JsonErrPos) gegen
#    erwartete Werte in api.lyx.
cd "$(dirname "$0")/.." || exit 1
LYXC="${LYXC:-./lyxc}"
_g="$(dirname "$0")/lib/lyxc_guard.sh"; [ -f "$_g" ] || _g="$(dirname "$0")/../lib/lyxc_guard.sh"; . "$_g"   # #1294
PASS=0; FAIL=0
pr() { if [ "$1" = ok ]; then PASS=$((PASS+1)); echo "PASS $2"; else FAIL=$((FAIL+1)); echo "FAIL $2"; fi; }
REPO=$(pwd)
D="$REPO/tests/json_baum_3264"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ulimit -v 8000000

"$LYXC" --std-path="$REPO" "$D/harness.lyx" -o "$T/harness" > "$T/l1.log" 2>&1 || { echo "FAIL harness uebersetzt nicht: $(grep -m1 -i 'error\|sema' "$T/l1.log")"; exit 1; }
"$LYXC" --std-path="$REPO" "$D/api.lyx" -o "$T/api" > "$T/l2.log" 2>&1 || { echo "FAIL api uebersetzt nicht: $(grep -m1 -i 'error\|sema' "$T/l2.log")"; exit 1; }

# --- Feldzugriff --------------------------------------------------------------
exp_api='ok 1
wurzel 5
anzahl 5
a.b typ 2
a.b wert 1
fehlt -1
feld auf Zahl -1
l[1][1] 1
l[2] fehlt -1
s laenge 3
t bool 1
n typ 0
erstes Kind Schluessel laenge 1
fehler ok 0 code 2 pos 5'
got_api=$( ( timeout 60 "$T/api" ) 2>/dev/null )
[ "$got_api" = "$exp_api" ] && pr ok "Feldzugriff: Objekt-Schluessel, Array-Index, Zahl, String-Laenge, bool, null, Fehler mit Position" \
  || pr no "Feldzugriff weicht ab: $(echo "$got_api" | tr '\n' '|')"

# --- Testvektoren ---------------------------------------------------------------
cd "$D/vektoren" || exit 1
( timeout 120 "$T/harness" *.json > "$T/out.txt" 2>&1 )
cd "$REPO" || exit 1
grep " OK " "$T/out.txt" | sed 's#^vektoren/##; s#\.json OK #\t#' | sort > "$T/got_y.tsv"
sort "$D/erwartung.txt" > "$T/exp_y.tsv"
ny=$(wc -l < "$T/got_y.tsv")
if diff -q "$T/exp_y.tsv" "$T/got_y.tsv" >/dev/null && [ "$ny" = 38 ]; then
  pr ok "gueltige Dokumente: $ny von 38 akzeptiert, kanonische Form je Knoten == Erwartung (f64-Bits, Bytes, Reihenfolge)"
else
  pr no "gueltige Dokumente weichen ab (akzeptiert $ny): $(diff "$T/exp_y.tsv" "$T/got_y.tsv" | head -4 | tr '\n' '|')"
fi
grep " ERR " "$T/out.txt" | sed 's#^vektoren/##; s#\.json ERR # #' | awk '{print $1"\t"$2"\t"$3}' | sort > "$T/got_n.tsv"
sort "$D/erwartung_fehler.txt" > "$T/exp_n.tsv"
nn=$(wc -l < "$T/got_n.tsv")
if diff -q "$T/exp_n.tsv" "$T/got_n.tsv" >/dev/null && [ "$nn" = 60 ]; then
  pr ok "ungueltige Dokumente: $nn von 60 abgelehnt, Code und Position je Fall == Erwartung"
else
  pr no "ungueltige Dokumente weichen ab (abgelehnt $nn): $(diff "$T/exp_n.tsv" "$T/got_n.tsv" | head -6 | tr '\n' '|')"
fi

# --- Grenzen (erzeugt, mit Python als Hilfsmittel) ------------------------------
python3 -I - "$T" <<'PY'
import sys, os
T = sys.argv[1]
def w(name, data):
    open(os.path.join(T, name), "wb").write(data)
w("arr128.json", b"[" * 128 + b"]" * 128)
w("arr129.json", b"[" * 129 + b"]" * 129)
w("obj128.json", b'{"a":' * 128 + b"1" + b"}" * 128)
w("obj129.json", b'{"a":' * 129 + b"1" + b"}" * 129)
w("max.json", b'"' + b"a" * (16777216 - 2) + b'"')
w("gross.json", b'"' + b"a" * (16777217 - 2) + b'"')
w("max_erwartung.txt", ("OK S" + "61" * (16777216 - 2) + ";\n").encode())
PY
( cd "$T" && timeout 300 "$T/harness" arr128.json arr129.json obj128.json obj129.json max.json gross.json > "$T/gr.txt" 2>&1 )
l_arr128=$(grep "^arr128.json" "$T/gr.txt" | sed 's/^[^ ]* //'); l_arr129=$(grep "^arr129.json" "$T/gr.txt" | sed 's/^[^ ]* //')
[ "${l_arr128:0:3}" = "OK " ] && pr ok "Verschachtelung Array 128 wird akzeptiert" || pr no "Array 128: $l_arr128"
[ "$l_arr129" = "ERR 6 128" ] && pr ok "Verschachtelung Array 129 wird abgelehnt (Tiefe, Position 128)" || pr no "Array 129: $l_arr129"
l_obj128=$(grep "^obj128.json" "$T/gr.txt" | sed 's/^[^ ]* //'); l_obj129=$(grep "^obj129.json" "$T/gr.txt" | sed 's/^[^ ]* //')
[ "${l_obj128:0:3}" = "OK " ] && pr ok "Verschachtelung Objekt 128 wird akzeptiert" || pr no "Objekt 128: $l_obj128"
[ "$l_obj129" = "ERR 6 640" ] && pr ok "Verschachtelung Objekt 129 wird abgelehnt (Tiefe, Position 640)" || pr no "Objekt 129: $l_obj129"
cmp -s <(grep "^max.json" "$T/gr.txt" | sed 's/^[^ ]* //') "$T/max_erwartung.txt" && pr ok "Eingabe 16 MiB (16777216 Byte) wird akzeptiert, Wert vollstaendig" \
  || pr no "Eingabe 16 MiB: Ausgabe weicht ab (Laenge $(grep '^max.json' "$T/gr.txt" | wc -c))"
l_gross=$(grep "^gross.json" "$T/gr.txt" | sed 's/^[^ ]* //')
[ "$l_gross" = "ERR 7 0" ] && pr ok "Eingabe 16 MiB + 1 wird abgelehnt (Groesse, Position 0)" || pr no "Eingabe 16 MiB + 1: $l_gross"

echo "--- $PASS PASS, $FAIL FAIL"
[ "$FAIL" -eq 0 ] || exit 1
echo "OK: std.json Baumparser (#3264)"
