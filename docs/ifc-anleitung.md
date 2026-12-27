# Geheimnisse im Programm verfolgen mit `--flow`

Diese Anleitung ist für alle, die in Lyx mit Passwörtern oder anderen geheimen Daten arbeiten.
Sie zeigt, wie der Compiler `lyxc` die Weitergabe solcher Daten prüft.

Stand: lyxc 1.3.15B, nur Linux auf x86-64. Fachprüfung offen.

## Daten kennzeichnen

Ein Attribut vor einem Typ kennzeichnet alle Werte dieses Typs.

| Attribut | Werte dürfen nicht |
|---|---|
| `@confidential` | ins Log und ins Netz |
| `@local_only` | ins Netz |
| `@no_log` | ins Log |

Zum Log zählen Konsole, Dateien, Telemetrie und Fehlertexte.

## Prüfen

Der Schalter `--flow` wählt das Profil.

| Profil | Prüft | Ein ungeprüfter Weg (`LYX-FLOW-004`) |
|---|---|---|
| `report` | direkte Weitergabe; der Build läuft immer weiter | Hinweis |
| `explicit` | direkte Weitergabe | Hinweis, Ergebnis `UNPROVEN` |
| `strict` | zusätzlich Weitergabe über Bedingungen | Fehler |

Ohne `--flow` wird nichts geprüft.

## Beispiel

Speichern Sie dieses Programm als `demo.lyx`.

```lyx
import std.net.http;
@confidential
type Passwort = pchar;

fn melde(text: pchar) {
    HTTPPost("audit.invalid"c, "/"c, text as int64, StrLen(text));
}

fn main(): int64 {
    var p: Passwort := "test-geheim"c;
    melde(p);
    return 0;
}
```

1. Übersetzen Sie das Programm: `lyxc demo.lyx --flow=explicit -o demo`
2. Lesen Sie die Meldung `LYX-FLOW-001`. Sie nennt den Weg von `p` über `melde` bis `HTTPPost`.
3. Ersetzen Sie den Aufruf `melde(p)` durch `melde("angemeldet"c)`.
4. Übersetzen Sie erneut. Der Befund `LYX-FLOW-001` ist weg.

Die Meldungen nennen Namen und Zeilen, nie die Werte.

## Fremde Bibliotheken und vorübersetzte Units

Die Ausgabe nennt jede Stelle, die der Compiler nicht prüfen kann, als `IFC-Vertrauensannahme`.
Dazu gehören Aufrufe fremder Bibliotheken, Assembler, Funktionszeiger und direkte Speicherzugriffe.

Eine vorübersetzte Unit (`.lyu`) trägt ihre Angaben nur in diesen Fällen:

- Die Unit hat selbst IFC-Attribute.
- Sie wurde mit `--compile-unit --flow=explicit` übersetzt.

Sonst meldet `lyxc` die Unit als unbekannt.

## Verträge, Ausnahmen und Freigaben

Die Datei `--flow-trust=<Datei>` nennt, wem der Build vertraut.
Ein Vertrag für eine fremde Bibliothek sieht so aus:

```text
contract puts link=libc.so.6 lib=libc.so.6 sha256=<hex> abi=sysv64 params=1 owner=team-a log=0
```

Legen Sie die Bibliothek neben die Datei und tragen Sie ihre Prüfsumme ein (`sha256sum libc.so.6`).
Ändert sich die Bibliothek, bricht der Build mit `LYX-IFC-016` ab.

Alle Eintragsarten beschreibt `docs/ifc-spezifikation.md`, Abschnitte 8c bis 8f.

## Nicht abgedeckt

- Zeitverhalten, Speicheradressen und Mikroarchitektur
- ob eine Schleife endet
- Fehler im Compiler oder im Betriebssystem
- ob der Lader zur Laufzeit die Bibliothek aus dem Vertrag nimmt
- Aussagen zum Datenschutzrecht

## Meldungen ohne Geheimnis

`lyxc` liest auch die Standardbibliothek und verfolgt Kennzeichnungen durch ihre Funktionen.
Speicherinhalte und Daten von außen bleiben trotzdem unbekannt: aus Puffern, dem Netz, Dateien und Kindprozessen.
Geben Sie solche Daten aus, erscheint `LYX-FLOW-004`, auch ohne Geheimnis.
Unter `strict` bricht der Build dann ab.

Eine Lücke bleibt offen.
Speichern Sie den Zeiger auf einen Puffer in einer Modulvariable oder einem Feld, und eine andere Funktion schreibt darüber.
`lyxc` sieht den neuen Inhalt dann nicht immer. Verlassen Sie sich in diesem Fall nicht auf eine leere Meldungsliste.

## Aufwand

Das erzeugte Programm ist mit und ohne `--flow=explicit` bytegleich. Es läuft also gleich schnell.

Die Bauzeit steigt, weil `lyxc` die Standardbibliothek mitliest.
Gemessen wurde der Median aus fünf Läufen, Last der Maschine etwa 2.

| Programm | ohne `--flow` | mit `--flow=explicit` |
|---|---:|---:|
| `mp3_player.lyx` | 70 ms | 90 ms |
| `test_aes_vector.lyx` | 80 ms | 120 ms |
| `test_redis_all_ops.lyx` | 1050 ms | 1290 ms |
| `test_redis_setget.lyx` | 50 ms | 60 ms |
| `test_aes_debug.lyx` | 80 ms | 110 ms |

Der Speicherbedarf beim Bauen stieg bei diesen Programmen um höchstens 4 MB.
Die Programme erhielten für die Messung einen gekennzeichneten Typ.
