#!/bin/bash
# Erzeugt src/backend/builtin_namen.lyx aus src/backend/_builtin_ids.md.
#
# #3158: Scheitert ein Builtin auf einem Backend, nannte die Meldung nur die
# ID ("Builtin-ID 16 ist fuer dieses Backend nicht umgesetzt"). Geschrieben hat
# der Anwender aber `IntToStr`. Eine ID traegt mehrere Namen (16: IntToStr,
# StrFromInt, EPrintInt), die Meldung kann den Namen also nicht raten -- sie
# braucht die Abbildung ID -> Namen. Die steht schon in der Belegungsliste;
# eine zweite, von Hand gepflegte Fassung liefe auseinander, und die Folge
# waere eine Meldung, die einen FALSCHEN Namen nennt -- schlimmer als eine, die
# nur die Nummer nennt. Deshalb wird sie erzeugt:
#
#   src/backend/_builtin_ids.md  ->  (dieses Skript)  ->  src/backend/builtin_namen.lyx
#
# Gelesen wird jede Tabelle der Belegungsliste, deren Kopf eine Namensspalte
# traegt: "Lowering von", "Name", "Lyx-Name" oder "Aufruf". Eine Zeile mit
# Nummer, aber ohne lesbaren Namen laesst das Skript scheitern (Exit 1), statt
# die ID stumm wegzulassen.
#
# Aufruf:
#   tools/builtin_namen_erzeugen.sh            # erzeugen
#   tools/builtin_namen_erzeugen.sh --pruefen  # nur vergleichen, nichts schreiben
set -u
cd "$(dirname "$0")/.." || exit 1

QUELLE="src/backend/_builtin_ids.md"
ZIEL="${BUILTIN_NAMEN_ZIEL:-src/backend/builtin_namen.lyx}"   # Umlenkung nur fuer den Waechtertest
PRUEFEN=0
[ "${1:-}" = "--pruefen" ] && PRUEFEN=1

TMP=$(mktemp); trap 'rm -f "$TMP"' EXIT

python3 -I - "$QUELLE" > "$TMP" <<'PY'
import re, sys

SPALTEN = ["Lowering von", "Name", "Lyx-Name", "Aufruf"]

namen = {}          # ID -> [Namen in Reihenfolge des Auftretens]
ohne = []           # IDs, deren Zeile keinen Namen hergibt
spalte = None       # Index der Namensspalte der laufenden Tabelle

def zellen(zeile):
    # Zeilen der Tabellen enthalten kein maskiertes '|' ausserhalb von Backticks;
    # innerhalb von Backticks (`a || b`) darf es vorkommen.
    teile, cur, tick = [], "", False
    for ch in zeile.strip().strip("|"):
        if ch == "`": tick = not tick
        if ch == "|" and not tick:
            teile.append(cur.strip()); cur = ""
        else:
            cur += ch
    teile.append(cur.strip())
    return teile

for zeile in open(sys.argv[1], encoding="utf-8"):
    if not zeile.startswith("|"):
        if zeile.strip() == "":         continue
    z = zellen(zeile)
    if re.fullmatch(r":?-+:?", z[0].replace(" ", "")) or all(re.fullmatch(r":?-*:?", c.replace(" ", "")) for c in z):
        continue
    if z[0] == "ID":
        spalte = None
        for n in SPALTEN:
            if n in z:
                spalte = z.index(n); break
        continue
    if not re.fullmatch(r"\d+", z[0]):
        continue
    nr = int(z[0])
    if spalte is None or spalte >= len(z):
        ohne.append(nr); continue
    zelle = z[spalte]
    gefunden = []
    ticks = re.findall(r"`([^`]*)`", zelle)
    for t in ticks:
        m = re.match(r"\s*([A-Za-z_][A-Za-z_0-9]*)", t)
        if m: gefunden.append(m.group(1))
    if not ticks:
        # Name ohne Backticks (Tabellen "| ID | LyxOS-Nr | Name | ..."): die Zelle selbst.
        m = re.match(r"\s*([A-Za-z_][A-Za-z_0-9]*)\s*$", zelle)
        if m: gefunden.append(m.group(1))
    if not gefunden:
        ohne.append(nr); continue
    lst = namen.setdefault(nr, [])
    for g in gefunden:
        if g not in lst: lst.append(g)

if ohne:
    sys.stderr.write("FEHLER: Zeile(n) ohne lesbaren Namen in " + sys.argv[1] + ": "
                     + ", ".join(str(n) for n in sorted(set(ohne)) if n not in namen) + "\n")
    # Eine ID, die in einer Tabelle ohne Namen steht, in einer anderen aber einen
    # hat, ist abgedeckt; nur die ohne jeden Namen sind ein Fehler.
    if any(n not in namen for n in ohne):
        sys.exit(1)

print("""// src/backend/builtin_namen.lyx -- Namen je Builtin-ID, fuer Meldungen.
//
// ERZEUGT von tools/builtin_namen_erzeugen.sh aus src/backend/_builtin_ids.md.
// NICHT VON HAND PFLEGEN -- neu erzeugen, sonst laufen zwei Staende auseinander
// und eine Meldung nennt einen falschen Namen (#3158).
//
// WOZU. Die Backends melden eine nicht behandelte ID. Der Anwender hat aber
// `IntToStr` geschrieben, nicht "Builtin 16". Eine ID deckt mehrere Namen ab
// (16: IntToStr, StrFromInt, EPrintInt); BuiltinNamen liefert ALLE, mit
// Komma getrennt, in der Reihenfolge der Belegungsliste.
//
// 0 heisst: die ID steht in der Belegungsliste nicht. Das ist KEIN Grund, eine
// Meldung zu unterdruecken -- der Aufrufer meldet weiter laut und nennt die
// Datei, es fehlt nur der Name.

unit src.backend.builtin_namen;

pub fn BuiltinNamen(id: int64): pchar {""")
for nr in sorted(namen):
    print('  if (id == %d) { return "%s"c; }' % (nr, ", ".join(namen[nr])))
print("  return 0 as pchar;")
print("}")
print("""
// Hinter der ID in einer Meldung: ` (IntToStr, StrFromInt, EPrintInt)`. Kennt die
// Belegungsliste die ID nicht, steht nichts da -- die Meldung bleibt laut und
// nennt weiter die Datei; geraten wird kein Name.
pub fn BuiltinNamenAn(id: int64) {
  var n: pchar := BuiltinNamen(id);
  if (n != 0 as pchar) {
    EPrintStr(" ("c);
    EPrintStr(n);
    EPrintStr(")"c);
  }
}""")
PY
rc=$?
if [ "$rc" != "0" ]; then echo "Erzeugung gescheitert (Exit $rc)"; exit 1; fi
ANZ=$(grep -c 'if (id == ' "$TMP")

if [ "$PRUEFEN" = "1" ]; then
    if diff -q "$ZIEL" "$TMP" >/dev/null 2>&1; then
        echo "aktuell: $ZIEL stimmt mit $QUELLE ueberein ($ANZ IDs)"
        exit 0
    fi
    echo "ABWEICHUNG: $ZIEL passt nicht zu $QUELLE"
    diff -u "$ZIEL" "$TMP" 2>/dev/null | sed -n '3,$p' | head -20
    echo "  Neu erzeugen: tools/builtin_namen_erzeugen.sh"
    exit 1
fi

cp "$TMP" "$ZIEL"
echo "geschrieben: $ZIEL ($ANZ IDs)"
