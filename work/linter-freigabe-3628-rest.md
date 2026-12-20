# Linter-Freigabe: Stand nach #3628

Bezug: #3628, Entwurf `work/linter-freigabe-ueber-funktionsgrenzen.md` (#3581).

## Umgesetzt

- W038 nennt die Funktion, wenn die zweite Freigabe ein Aufruf ist:
  `double free of 'c' (via call of 'Weg')`. Direktes `free()` behaelt den alten Text.
- W039 nennt die Funktion, wenn die Freigabe durch einen Aufruf geschah:
  `use after free of 'd' (freed by call of 'Weg')`.
  Umsetzung: `lnt_warnNameVia`, `lnt_freeCallOf` in `src/frontend/linter.lyx`.
- Test: `tests/linter_freigabe_3628_test.sh` (Meldungstext, Gegenprobe mit free(),
  Zwischenspeicher-Probe W013). Vor dem Fix 2 FAIL, danach 5/0.

## Nicht umgesetzt, mit Begruendung

### Methoden (`obj.M(a)`, `self.M(a)`) — seit #3803 teilweise umgesetzt

Umgesetzt, wenn das Ziel zur Uebersetzungszeit feststeht: Methode nicht
`virtual`/`override`/`abstract`, Klasse bzw. struct ohne Basisklasse, Empfaenger
ist `self`, ein Parameter oder eine lokale Variable mit genau diesem deklarierten
Typ oder der Klassenname. Gemessen: ein Aufruf ueber den Basistyp ruft die
nicht-virtuelle Basismethode auch dann, wenn das Objekt eine Ableitung mit
`override` ist. Test: `tests/linter_freigabe_methode_3803_test.sh`.

Offen: virtuelle Methoden, Klassen mit Basisklasse (auch geerbte Methoden),
Empfaenger aus Feld, Ausdruck, globaler Variable oder `?.`.

### Fremde Units

Der Linter liest keine Fremd-AST. Funktionen aus importierten Units bleiben unbekannt.
Gleiche Begruendung wie oben: die Aufloesung braucht Information, die der Linter nicht
hat. Ein Gegenstueck waere eine Signatur-Datei pro Unit; das ist ein eigener Entwurf.

## Mutanten (tools/lint_mutation.sh -f lnt_exprCls -O ROR, Test: linter_freigabe_3628_test.sh)

| Nr | Zeile | Aenderung | Urteil |
|----|-------|-----------|--------|
| 1  | 716 | `!=` -> `==` in der Umgehungsbedingung | ueberlebt, aequivalent (siehe unten) |
| 2  | 716 | `!=` -> `==` (andere Seite) | ueberlebt, aequivalent |
| 3  | 716 | `<` -> `<=` (ni = 0) | ueberlebt, aequivalent |
| 4  | 716 | `>=` -> `>` (ni = 2^30) | ueberlebt, nicht erreichbar |
| 5  | 717 | `>=` -> `>` am Tabellenrand | nicht in dieser Liste; frueher durch Absturz getoetet |
| 6  | 721 | Loeschschleife `<` -> `<=` | ueberlebt, aequivalent bis auf 8 Byte Ueberlauf |
| 7  | 726 | `==` -> `!=` beim Zwischenspeicher-Treffer | GETOETET (W013 schweigt ohne Rechnung) |

Aequivalenz: `lnt_exprCls` ist ein Zwischenspeicher. Der Schluessel ist `clsEpoche`, und
jede Aenderung der Variablentabelle erhoeht die Epoche (Zeilen 593, 652, 660, 1159, 2627,
2846). Die Rechnung `lnt_exprClsRoh` ist eine reine Funktion von Baum und Variablentabelle.
Ein Treffer liefert also denselben Wert wie die Rechnung. Die Mutanten 1-4 und 6 aendern
nur, OB der Zwischenspeicher befragt wird, nicht den Wert. Ihr Effekt ist Laufzeit
(bei Mutante 1/2 eine Umgehung fuer BINOP oder UNOP). Ein 60000-Glieder-Ausdruck lief in
0,6 s; eine Zeitgrenze, die diese Mutanten sicher trifft, ist nicht ermittelt. Ein Zaehler
der Rechnungen waere der saubere Weg; das ist ein eigenes Werkzeug.
