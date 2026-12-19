# Entwurf: Freigabeprüfung über Funktionsgrenzen (W038, W039)

Status: Entwurf, Fachprüfung offen. Nichts davon ist umgesetzt. Bezug: #3533, #3408 Stufe 3.
Stand des Codes: `src/frontend/linter.lyx` in Version 1.3.7C.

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

- OFFEN: Behalten W038 und W039 ihre Nummern? Vorschlag: ja, der Text nennt die aufgerufene Funktion.
- OFFEN: Gehört die Prüfung später in `sema`? Nur `sema` kennt Typen und importierte Units.
- OFFEN: Übergibt ein Aufruf denselben Block an zwei freigebende Parameter, ist das meldbar. Soll Stufe 3 das tun?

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
