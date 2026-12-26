# Typisierte Testbeschreibung (#3769)

`lyxc prog.lyx -o prog --fdc-model prog.fdc` prüft eine Testbeschreibung gegen das Programm.
Die Datei ist keine Lyx-Grammatik. Sie ändert das Erzeugnis nicht.
Attribute wie `@requires` kommen erst nach dem Pilot.

## Beispiel

Programm `c.lyx`:

```
fn fits(capacity: u64, used: u64, required: u64): bool { return required <= capacity - used; }
```

Beschreibung `c.fdc`:

```
model kapazitaet version 3
symbol c.fits
input capacity: u64 [0 .. 100] unit bytes
input used: u64 [0 .. 100] unit bytes
input required: u64 [0 .. 100] unit bytes
assume used <= capacity owner "team-fsw" source "REQ-12"
trigger required > capacity - used
ensures result == (math(used) + math(required) <= math(capacity))
state Frei, Belegt
initial Frei
event Start, Ende
success Frei Start -> Belegt
ignore Frei Ende "kein Vorgang offen"
reject Belegt Start
success Belegt Ende -> Frei
```

## Anweisungen

Eine Anweisung je Zeile. `//` beginnt einen Kommentar.

| Anweisung | Bedeutung |
| --- | --- |
| `model <name> version <n>` | Name und Modellversion |
| `symbol <unit>.<funktion>` | freie Funktion, dieselbe Kennung wie im Bericht |
| `input <param>: <typ> [lo .. hi] unit <name>` | eine Zeile je Parameter; Bereich und Einheit sind wahlfrei |
| `assume <ausdruck> owner "…" source "…"` | Annahme mit Eigentümer und Quelle |
| `trigger <ausdruck>` | Auslöser, der erreichbar sein muss |
| `ensures <ausdruck>` | Nachbedingung; bleibt `UNPROVEN` (#3770) |
| `state`, `event`, `initial` | Zustände, Ereignisse, Startzustand |
| `success <z> <e> -> <neu>` | Erfolg |
| `reject <z> <e>` | kontrollierte Ablehnung; der Zustand bleibt |
| `ignore <z> <e> "Begründung"` | bewusst ohne Wirkung |
| `degrade <z> <e> -> <neu> outputs "…" deadline <n> <einheit> return "…" responsible "…"` | degradierter Betrieb |

## Ausdrücke

Typen: `bool`, `u8` bis `u64`, `i8` bis `i64` (auch `uint…`, `int…`).
Operatoren: `|| && ! == != < <= > >= + - *`, dazu `or`, `and`, `not`, Klammern.
`math(x)` steht für die Rechnung über den ganzen Zahlen; so rechnet jeder Ausdruck.
`result` und `old(<param>)` gibt es nur in `ensures`.
Multipliziert wird nur mit Konstanten. Aufrufe sind nicht erlaubt.
Einheiten müssen gleich sein. Frei sind nur Konstanten und `result`.
Eine Eingabe ohne Einheit passt nicht zu einer mit Einheit.

## Fehler (die Übersetzung bricht ab)

| Code | Fall |
| --- | --- |
| `LYX-EVID-002` | Kennung schon vergeben |
| `LYX-EVID-003` | unbekannter Name, unbekannte Anweisung, Syntax |
| `LYX-EVID-004` | falsche Zielart, `result`/`old` am falschen Ort |
| `LYX-EVID-005` | doppelte Angabe, zwei Reaktionen für ein Paar |
| `LYX-EVID-006` | Typ- oder Einheitenfehler |

## Verpflichtungen

`LYX-EVID-007` warnt bei jedem Status ungleich `PASS`. Die Übersetzung läuft weiter.

| Art | `PASS`, wenn |
| --- | --- |
| `fdc_domain` | eine Belegung alle Annahmen erfüllt |
| `fdc_trigger_<n>` | eine zulässige Belegung den Auslöser erfüllt |
| `fdc_reactions` | jedes erreichbare Paar aus Zustand und Ereignis eine Reaktion hat; ohne `state`/`event` bleibt sie offen |
| `fdc_ensures_<n>` | nie (#3770) |

`lyxc` sucht Belegungen an den Grenzen und an den Konstanten ±1.
Ist jede Spanne höchstens 4096 Werte breit und das Produkt höchstens 2.000.000,
prüft `lyxc` alle Belegungen. Nur dann ergibt ein fehlender Zeuge `FAIL`, sonst `UNPROVEN`.
Ein `u64` ohne Bereich zählt nie als vollständig.
Ist Domäne, Auslöser oder Reaktion nicht belegt, bekommt keine Verpflichtung der Funktion `PASS`.

## Grenzen

Die Prüfung rechnet am Modell und ist auf jedem Ziel gleich. Das Zielprofil steht nur im Bericht.
Höchstens 16 Parameter, 64 Zustände, 64 Ereignisse, 64 Ausdrücke je Art, ein Modell je Aufruf.
Methoden und generische Funktionen sind nicht geprüft.
