# Entwurf: Freigabeprüfung über Funktionsgrenzen (W038, W039)

Status: umgesetzt in `src/frontend/linter.lyx` (#3581, Branch fix/t1c-d). Bezug: #3533, #3408 Stufe 3.
Stand des Codes beim Entwurf: `src/frontend/linter.lyx` in Version 1.3.7C.

Umsetzung: `lnt_computeFrees` (Vorlauf in `Lint`), `lnt_freeArg` (direkt und ueber
Aufruf), `lnt_freesName`. Die Sonden stehen in `examples/ln3581_freigabe_funktion.lyx`
(Meldung und Gegenproben aus der Tabelle unten). Messung am Bestand (std/, src/,
`--warn-all`): siehe Abschnitt "Korpus" am Ende.

## Heutiger Stand

W038 meldet ein doppeltes `free`. W039 meldet einen Zugriff nach `free`.
Beide Regeln sehen nur eine Funktion:

- `lnt_freeTarget` erkennt nur die Anweisung `free(p, ..)` mit einer lokalen Variable `p`.
- `lnt_mustFree` erkennt eine Freigabe auf jedem Zweig eines `if`/`else`.
- `lnt_scanAliases` erkennt `var q := p;` im selben Block.

Gibt eine eigene Funktion den Block frei, bleibt der Linter still:

```lyx
import src.std.alloc;

fn Weg(p: int64) { free(p, 8); }

fn Fehler() {
  var a: int64 := alloc(8);
  Weg(a);
  free(a, 8);   // doppelte Freigabe, heute ohne Meldung
}
```

## Ziel und Grenze

Stand #3824: Fremde Units und Methoden sind inzwischen abgedeckt, siehe
`work/linter-freigabe-3628-rest.md`. Die Liste unten beschreibt den Entwurf.

Der Linter meldet nur Freigaben, die auf jedem Weg stattfinden.
Eine übersehene Freigabe ist hinnehmbar. Eine falsche Meldung ist es nicht.

Nicht Teil des Vorschlags:

- Funktionen aus importierten Units. Der Linter liest nur die Eingabedatei.
- Methoden, Funktionszeiger und virtuelle Aufrufe. Der Linter kennt keine Typen.
- Zeiger in Feldern, Elementen oder globalen Variablen.
- Freigaben in Schleifen, `switch` und `try`.

## Vorschlag: Zusammenfassung je Funktion

Für jede freie Funktion der Datei entsteht eine Bitmenge `gibtFrei`.
Bit `i` bedeutet: Die Funktion gibt Parameter `i` auf jedem Weg frei.

Ein Parameter bekommt sein Bit, wenn alle Bedingungen gelten:

1. Eine Anweisung des Rumpfs erfüllt `lnt_mustFree` für den Parameternamen.
2. Davor bindet keine Anweisung den Namen neu (`lnt_walk`, Modus 2).
3. Davor verlässt keine Anweisung die Funktion (`return`, `throw`), auch nicht verschachtelt.
4. Der Funktionsname kommt in der Datei genau einmal vor.

Ein Vorlauf vor dem eigentlichen Lint berechnet die Mengen.
So gilt auch eine Funktion, die weiter unten in der Datei steht.

Eine Funktion kann den Parameter an eine zweite Funktion weiterreichen.
Deshalb wiederholt der Vorlauf die Berechnung, bis sich kein Bit ändert.
Bits kommen nur hinzu, darum endet die Wiederholung.
Eine reine Rekursion ohne eigenes `free` setzt kein Bit.

Danach liefert `lnt_freeTarget` auch für `Weg(a)` die Variable `a`.
Die Folgeprüfungen `lnt_scanFreed` und `lnt_scanAliases` bleiben unverändert.
Gibt ein Aufruf mehrere Parameter frei, muss die Funktion eine Liste liefern.

## Entscheidungen, die vor der Umsetzung offen sind

- Entschieden: W038 und W039 behalten ihre Nummern.
- Rest: Der Meldetext nennt die aufgerufene Funktion noch nicht (Text unverändert `double free of 'a'`).
- Rest: Die Prüfung bleibt im Linter. Ob sie nach `sema` gehört (Typen, importierte Units), ist offen.
- Entschieden: Übergibt ein Aufruf dieselbe Variable an zwei freigebende Parameter, wird das NICHT
  gemeldet. Die Prüfung sieht nur Anweisungen hinter dem Aufruf, nicht die Anweisung selbst.
  Übersehen ist hinnehmbar (Ziel: keine falsche Meldung).
- Umfang über den Entwurf hinaus: Der Name muss im ganzen Baum genau einmal als Funktion
  vorkommen (Methoden und verschachtelte eingerechnet). Dazu Parameter bis Index 61.

## Nachweis bei der Umsetzung

Jede Zeile braucht eine Sonde mit Meldung und eine Gegenprobe ohne Meldung:

| Fall | Meldung | Gegenprobe |
|---|---|---|
| Freigabe in Funktion, dann `free` | W038 | Zuweisung zwischen Aufruf und `free` |
| Freigabe in Funktion, dann `peek64` | W039 | Funktion gibt nur auf einem Zweig frei |
| Weiterreichen über zwei Funktionen | W038 | Rekursion ohne `free` |
| Funktion steht nach dem Aufrufer | W038 | Funktionsname doppelt vergeben |
| Früher `return` vor dem `free` | keine | dieselbe Funktion ohne `return` |

Vor dem Einschalten läuft `WARN_ALL=1 make lint`. Jeder neue Treffer wird an der Quelle gelesen.

## Korpus (1.3.8A, #3581)

Messung: `--lint-only --warn-all` über alle 700 `.lyx` unter `std/` und `src/`, vor
und nach der Umsetzung (Fixpunkt-Compiler). Außerhalb von `src/frontend/linter.lyx`
gibt es keine Abweichung: kein neuer W038, kein neuer W039, keine andere Meldung.
Im Linter selbst kommen nur Stilmeldungen (W004, W009, W018) für die neuen
Funktionen dazu, weil der Linter nach seinem eigenen Stil gelesen wird.

Weitere Rest-Punkte: der Meldetext nennt die aufgerufene Funktion nicht. Eine
Freigabe nach `return`/`throw` in derselben Funktion bleibt unbemerkt (das ist
die Tabellenzeile "früher return"). Verschachtelte Funktionen werden nicht
gesondert geprüft; ihr Name zählt aber für die Eindeutigkeit mit.
