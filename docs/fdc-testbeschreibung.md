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
| `ensures <ausdruck>` | Nachbedingung; geprüft am Rumpf der Funktion |
| `global <name>: <typ> [lo .. hi] unit <name>` | Modulvariable der Unit, die die Funktion liest oder schreibt |
| `resource <id> state <global> capacity <a> take <a> put <a> accept <b> [shared [lock <sperre>]]` | Kapazitätsbilanz der Modulvariable `<global>` |
| `timeout <id> open <p> reply <p> limit <p> tick <p> bound <global>` | Timeout-Automat der Schrittfunktion |
| `task <funktion>`, `interrupt <funktion>`, `dma <name>` | Kontexte für „Nebenläufigkeit und Ereignisbilanz“ |
| `events <id> coalesce\|count\|ordered state <global> producer <f> consumer <f> […]` | Ereignisvertrag |
| `budget <n>` | höchstens `n` Belegungen und Beweisschritte; Vorgabe 2.000.000 |
| `state`, `event`, `initial` | Zustände, Ereignisse, Startzustand |
| `success <z> <e> -> <neu>` | Erfolg |
| `reject <z> <e>` | kontrollierte Ablehnung; der Zustand bleibt |
| `ignore <z> <e> "Begründung"` | bewusst ohne Wirkung |
| `degrade <z> <e> -> <neu> outputs "…" deadline <n> <einheit> return "…" responsible "…"` | degradierter Betrieb |

## Überwachung, Zeit und Stack

| Anweisung | Pflicht im Bericht |
| --- | --- |
| `monitor <id> primary <f> check <g> [accept <name> …]` | `fdc_independent_<id>`: gemeinsamer Helfer, gemeinsame Modulvariable oder externe Wirkung ist `FAIL`; unbekannter Knoten ist `UNPROVEN` |
| `time <id> exec\|reaction <n> us [measured <m> source "…"]` | `fdc_exec_time_<id>` oder `fdc_reaction_deadline_<id>`: ohne Zielmodell immer `UNPROVEN`, mit Messwert `MEASURED` |
| `stack <id> local <n> B` | `fdc_stack_local_<id>`: eigener Rahmen der Funktion am x86-64-Erzeugnis |

`@wcet` zählt Iterationen, keine Zeit. Der transitive Stack kommt aus `@performance(max_stack: …)`.
Erklärt die Beschreibung einen `interrupt`, ergänzen `time` und `stack` die offene Pflicht `fdc_interrupt_depth`.
Beispiele: `tests/fdc_lockstep_3779_test.sh` und `tests/fdc_zeitbericht_3781_test.sh`.

## Ausdrücke

Typen: `bool`, `u8` bis `u64`, `i8` bis `i64` (auch `uint…`, `int…`).
Operatoren: `|| && ! == != < <= > >= + - *`, dazu `or`, `and`, `not`, Klammern.
`math(x)` steht für die Rechnung über den ganzen Zahlen; so rechnet jeder Ausdruck.
`result` und `old(<param>)` gibt es nur in `ensures`.
Multipliziert wird nur mit Konstanten. Aufrufe sind nicht erlaubt.
In `ensures` steht ein Name für den Wert beim Aufruf; Modulvariablen nur als `old(x)`.
Einheiten müssen gleich sein. Frei sind nur Konstanten und `result`.
Eine Eingabe ohne Einheit passt nicht zu einer mit Einheit.

## Fehler (die Übersetzung bricht ab)

| Code | Fall |
| --- | --- |
| `LYX-FDC-002` | Kennung schon vergeben |
| `LYX-FDC-003` | unbekannter Name, unbekannte Anweisung, Syntax |
| `LYX-FDC-004` | falsche Zielart, `result`/`old` am falschen Ort |
| `LYX-FDC-005` | doppelte Angabe, zwei Reaktionen für ein Paar |
| `LYX-FDC-006` | Typ- oder Einheitenfehler |

## Verpflichtungen

`LYX-FDC-007` warnt bei jedem Status ungleich `PASS`. Die Übersetzung läuft weiter.

| Art | `PASS`, wenn |
| --- | --- |
| `fdc_domain` | eine Belegung alle Annahmen erfüllt |
| `fdc_trigger_<n>` | eine zulässige Belegung den Auslöser erfüllt |
| `fdc_reactions` | jedes erreichbare Paar aus Zustand und Ereignis eine Reaktion hat; ohne `state`/`event` bleibt sie offen |
| `fdc_ensures_<n>` | siehe „Nachbedingungen am Rumpf“ |
| `fdc_resource_<id>` | siehe „Kapazitätsbilanz“ |
| `fdc_timeout_<id>` | siehe „Timeout-Automat“; mit `timeout` und ohne `state`/`event` entfällt `fdc_reactions` |

`lyxc` sucht Belegungen an den Grenzen und an den Konstanten ±1.
Ist jede Spanne höchstens 4096 Werte breit und das Produkt höchstens 2.000.000,
prüft `lyxc` alle Belegungen. Nur dann ergibt ein fehlender Zeuge `FAIL`, sonst `UNPROVEN`.
Ein `u64` ohne Bereich zählt nie als vollständig.
Ist Domäne, Auslöser oder Reaktion nicht belegt, bekommt keine Verpflichtung der Funktion `PASS`.

## Nachbedingungen am Rumpf

`lyxc` vergleicht zwei Darstellungen der Funktion.

- **Maschine:** 64-Bit-Arithmetik mit Umlauf. Gekürzt wird nur beim Speichern (Variable, Rückgabe, `as`).
  Ein Vergleich rechnet vorzeichenlos, wenn eine Seite eine Variable mit vorzeichenlosem Typ oder ein `as` darauf ist.
- **Mathematik:** der Ausdruck hinter `ensures` über die ganzen Zahlen.

| Ergebnis | Bedeutung |
| --- | --- |
| `FAIL` | eine konkrete Belegung verletzt die Bedingung oder bricht ab (Division durch null); der Bericht nennt sie und die erste Kürzung. Nachweisart `EXHAUSTIVE`, wenn alle Belegungen liefen, sonst `TESTED` |
| `PASS`, `EXHAUSTIVE` | jede Eingabe hat höchstens 4096 Werte und alle Belegungen liegen im Budget |
| `PASS`, `STATIC_PROOF` | kein Gegenbeispiel, und der Beweis über lineare Ungleichungen gelingt für jeden Pfad |
| `UNPROVEN` | kein Gegenbeispiel und kein Beweis; der Bericht nennt die Ursache |
| `UNSUPPORTED` | der Rumpf oder das Ziel liegt außerhalb der Teilmenge |

Beziehungen wie `used <= capacity` bleiben im Beweis erhalten.
Ein `u64`-Ergebnis mit gesetztem Bit 63 ist größer als jede Zahl im Modell.
Entscheidbar ist dann nur ein Vergleich mit `result` allein, sonst bleibt die Bedingung offen.
`FAIL` entsteht nie aus dem Beweis, nur aus einer ausgeführten Belegung.

Teilmenge des Rumpfs: Parameter und Modulvariablen mit `bool`, `u8`..`u64`, `i8`..`i64`;
`var`, `con`, `:=`, `if`, `return`; `con` der Unit mit Typ `int64` und Ganzzahlliteral; `+ - * / %`, `!`, `&&`, `||`, Vergleiche, `as`.
Aufrufe, Schleifen, Zeiger, Felder, Float, Bit- und Schiebeoperatoren und `@`-Direktiven ergeben `UNSUPPORTED`.
Der Beweis kennt keine Produkte zweier Variablen und teilt nur durch positive Konstanten.
Die Prüfung gilt nur für das Ziel x86-64 Linux.

## Kapazitätsbilanz

```
global used: u32
resource opstack state used capacity capacity take 2 * n put 1 accept result
```

`C` ist `capacity`, `D` ist `take`, `P` ist `put`, `U` der Stand beim Aufruf.
`accept` nennt, wann die Funktion die Operation ausgeführt hat.
`lyxc` setzt `0 <= U <= C` für alle Ressourcen voraus und prüft am Rumpf.
Ohne zulässige Belegung bleibt die Verpflichtung offen.
Bei Modulvariablen nimmt der Bericht an, dass kein anderer sie währenddessen beschreibt.


| Pflicht | Aussage |
| --- | --- |
| Annahme | gilt `accept`, so passt diese Ressource: `0 <= D <= U` und `0 <= P <= C - (U - D)` |
| Ablehnung begründet | gilt `accept` nicht, so passt mindestens eine Ressource des Modells nicht |
| Zwischenbelegung | jeder Schreibzugriff auf den Stand liegt in `0 .. C` |
| Erfolg | der Endstand ist `U - D + P` |
| Ablehnung | alle beschriebenen Modulvariablen haben ihren alten Wert |

Wer erst schreibt und dann entnimmt, braucht daher `U + P <= C`.
Eine Teiländerung vor einer Ablehnung ist zulässig, wenn die Funktion sie zurücknimmt.
Jede Ressource hat eine eigene ID und eine eigene Modulvariable.
Mit `shared` allein bleibt die Verpflichtung offen: ein Vorabvergleich reserviert nichts.

### Reservierung unter einer Sperre

```
resource opstack state used capacity capacity take 0 put 1 accept result shared lock lk
```

`lk` ist eine Modulvariable mit `int64` oder `u64` und keine `global`-Zeile.
`lyxc` erkennt genau zwei Formen:

```
while (atomic_cas(@lk, 0, 1) != 0) { cpu_pause(); }   // cpu_pause() ist wahlfrei
atomic_store(@lk, 0);                                 // auch als Startwert von `var`
```

Die Reservierung ist belegt, wenn alle Punkte gelten:

- Jeder Pfad der Funktion sperrt höchstens einmal.
- Jeder Zugriff auf eine Variable mit `global`-Zeile liegt zwischen Sperren und Freigeben.
- Vor jedem `return` ist die Sperre frei.
- Jede andere Funktion der Unit fasst Stand und Sperre nur zwischen den beiden Formen an,
  beide auf der obersten Ebene ihres Rumpfs.
- Diese Variablen und die Sperre sind nicht `pub`, und die Unit enthält keinen `asm`-Block.

Sonst bleibt die Verpflichtung `UNPROVEN`; der Bericht nennt die Ursache.
Andere atomare Verfahren, zum Beispiel eine Schleife mit `atomic_cas` auf dem Stand, prüft `lyxc` nicht.
Nimmt die Unit mit `@` die Adresse einer Modulvariable, bleibt die Verpflichtung `UNPROVEN`:
Von dort erreicht Zeigerrechnung auch den Stand. `@lk` in den beiden Formen ist erlaubt.
Zeigerrechnung aus anderen Units und Zugriffe über feste Adressen prüft `lyxc` nicht.
Der Bericht führt das als Annahme.
Schreibzugriffe über Zeiger oder Puffer liegen außerhalb der Teilmenge (`UNSUPPORTED`).

## Timeout-Automat

```
fn step(start: u8, reply: u8, limit: u8, tick: u8): u8 { … }   // Rückgabe: alarmierte ID oder 0
```

```
global st: u8 [0 .. 2]
global lim: u8 [1 .. 8]
timeout wd open start reply reply limit limit tick tick bound lim
```

`lyxc` führt den Rumpf aus, per Breitensuche von allen Anfangszuständen.
Jeden Schritt vergleicht es mit diesem Sollautomaten:

| Zustand | Ereignis | Reaktion | Folgezustand |
| --- | --- | --- | --- |
| Frei | Start mit neuer ID | Alter 0 | Wartend |
| Frei | Takt, Antwort | ohne Alarm | Frei |
| Wartend | Takt | Alter + 1, dann Vergleich; ab der Grenze Alarm zur ID | Wartend oder Gemeldet |
| Gemeldet | Takt, Grenzwechsel | kein weiterer Alarm | Gemeldet |
| Wartend, Gemeldet | passende Antwort | Vorgang beendet | Frei |
| Wartend, Gemeldet | Start, fremde Antwort | ohne Wirkung | unverändert |
| alle | gültige Grenze | gilt ab der nächsten Prüfung | unverändert |
| alle | ungültige Grenze | ohne Wirkung | unverändert |

Ein Aufruf ist ein Zeitpunkt. Er ist entweder ein Start (`start` = ID, der Rest 0)
oder enthält Antwort, Grenze und Takt; 0 heißt „nicht vorhanden“.
Bei gleichzeitigen Ereignissen gilt die Folge Antwort, Grenze, Takt.
Der Alterszähler sättigt an der oberen Grenze von `bound`.

- IDs sind 1 bis 3; nach dem Ende eines Vorgangs startet nie dieselbe ID.
- `bound` hat einen Bereich in 1 .. 64 und ist die gültige Grenze; alle Werte daraus sind Anfangszustände.
- Jede andere Modulvariable beginnt an ihrer unteren Bereichsgrenze; der Quelltext muss denselben Startwert haben.
- Der Startwert der Grenze im Quelltext muss in ihrem Bereich liegen.
- Als Grenzwechsel versucht `lyxc`: keinen, jeden gültigen Wert, je einen darunter und darüber und den größten Wert des Typs.
- Die Bereiche der `input`-Zeilen begrenzen die Ereignisse nicht. `assume` ist mit `timeout` nicht zugelassen.

| Ergebnis | Bedeutung |
| --- | --- |
| `PASS`, `EXHAUSTIVE` | alle erreichbaren Zustände geprüft |
| `FAIL` | kürzeste Ereignisfolge mit Auslöser, erwarteter und beobachteter Ausgabe |
| `UNPROVEN` | Budget erschöpft (`budget <n>`, höchstens 200.000 Zustände), eine Modulvariable verlässt ihren Bereich, oder die Frist hat eine Zeiteinheit |
| `UNSUPPORTED` | Rumpf außerhalb der Teilmenge |

Die Frist zählt Takte. Bleibt der Takt aus, folgt daraus keine Echtzeitzusage.
Nur x86-64 Linux.

## Nebenläufigkeit und Ereignisbilanz

```
model puls version 1
symbol g.post
task post
task take
events e count state offen producer post consumer take rejected weg capacity 8 lock sperre
```

Vollständige Zeile:

```
events <id> coalesce|count|ordered state <g> producer <f> consumer <f> [rejected <g>] [capacity <n>] [lock <g>] [strict]
```

Die Reihenfolge der Zusätze ist fest. `ordered` braucht `capacity`.

| Vertrag | Bedeutung |
| --- | --- |
| `coalesce` | mindestens ein Ereignis liegt vor; der Stand ist 0 oder 1; `consumer` gibt zurück, ob etwas vorlag |
| `count` | jedes Ereignis bleibt erhalten; `consumer` gibt die Zahl der übernommenen Ereignisse zurück |
| `ordered` | wie `count`; Reihenfolge und Inhalt prüft `lyxc` nicht, deshalb nie `PASS` |

`rejected` nennt den Zähler für ausdrücklich abgelehnte Ereignisse.
Ohne ihn zählt eine Ablehnung als stiller Verlust.
`strict` verbietet Verluste: Ist eine Ablehnung erreichbar, bleibt die Pflicht `UNPROVEN`.

Zwei Verpflichtungen entstehen:

| Art | `PASS`, wenn |
| --- | --- |
| `fdc_concurrency` | jede Modulvariable, die zwei Kontexte nutzen und einer beschreibt, nur atomar oder unter derselben Sperre benutzt wird |
| `fdc_events_<id>` | jeder Schritt von `producer` und `consumer` erzeugt = verarbeitet + ausstehend + abgelehnt erhält |

`lyxc` bildet je Kontext die Hülle über den Aufrufgraphen der Effektanalyse.
Die Hülle muss von `main` erreichbar sein.
Erlaubte Aufrufe darin sind Funktionen der Unit, `atomic_*`, `cpu_pause`, `exit`, `PrintStr`, `PrintStrLn` und `PrintInt`.
Diese Fälle ergeben `UNPROVEN`: ein anderer Aufruf, eine Adresse außerhalb von `atomic_*`,
ein Zugriff über Feld oder Zeiger,
eine `pub`-Variable, ein Zugriff außerhalb aller Kontexte und jede `dma`-Zeile.
Eine `lock`-Sperre zwischen Task und Interrupt ergibt `UNPROVEN`, weil sie verklemmen kann.
Eine gleichnamige Modulvariable in einer anderen Unit ergibt ebenfalls `UNPROVEN`.
Sperren und Freigeben haben dieselbe Form wie unter „Reservierung unter einer Sperre“.
Sperren in einer Schleife ergeben `UNPROVEN`, ebenso ein Konflikt, wenn ein Helfer unter einer Sperre läuft.

Ein Schritt ist nur dann unteilbar, wenn er die Sperre hält
oder höchstens ein `atomic_*` auf dem Stand und eines auf dem Ablehnungszähler ausführt.
CAS-Schleifen und andere lockfreie Verfahren ergeben `UNPROVEN`.

Für die Bilanz führt `lyxc` beide Rümpfe an den Bruchstellen ±9 aus (Konstanten, `capacity`, Typgrenzen).
`producer` und `consumer` haben keine Parameter. Gekürzte Konstanten ergeben `UNPROVEN`.
Erlaubt sind dafür nur Rechnungen um ±1 und Vergleiche mit Konstanten.
Passt ein `int64`-Zähler ohne `capacity` erst am Typende nicht, ist das Ergebnis `UNPROVEN`:
die Lastgrenze ist nicht belegt.

### Speicherordnung und Ziele

| Ziel | Ergebnis |
| --- | --- |
| x86-64 Linux | geprüft; `atomic_*` ist `seq_cst`, siehe `docs/atomics.md` |
| alle anderen | `UNSUPPORTED` |

Diese Annahmen prüft `lyxc` nicht:

- Alle Tasks, Interrupts und DMA-Zugriffe sind deklariert.
- Kein Kontext unterbricht sich selbst.
- Ein `int64`-Ablehnungszähler läuft nicht über.


## Grenzen

Domäne, Auslöser und Reaktionen rechnet `lyxc` am Modell; sie sind auf jedem Ziel gleich.
Höchstens 16 Parameter, 64 Zustände, 64 Ereignisse, 64 Ausdrücke je Art, 8 Ressourcen, ein Modell je Aufruf.
Methoden und generische Funktionen weist `lyxc` mit `LYX-FDC-004` ab;
die Kennung trägt daher keine Spezialisierung. Doppelte Funktionsnamen weist schon die Sprache ab.
