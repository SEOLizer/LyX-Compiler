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

## Nicht abgedeckt

- Zeitverhalten, Speicheradressen und Mikroarchitektur
- ob eine Schleife endet
- Fehler im Compiler oder im Betriebssystem
- Verträge und befristete Ausnahmen für fremde Bibliotheken (#3720)
- Aussagen zum Datenschutzrecht

## Meldungen ohne Geheimnis

`lyxc` liest auch die Standardbibliothek und verfolgt Kennzeichnungen durch ihre Funktionen.
Daten von außen bleiben trotzdem unbekannt: aus dem Netz, aus Dateien, aus Kindprozessen und aus rohem Speicher.
Geben Sie solche Daten aus, erscheint `LYX-FLOW-004`, auch ohne Geheimnis.
Unter `strict` bricht der Build dann ab.

## Aufwand

Das erzeugte Programm ist mit und ohne `--flow=explicit` bytegleich. Es läuft also gleich schnell.

Die Bauzeit steigt, weil `lyxc` die Standardbibliothek mitliest.
Gemessen wurde der Median aus drei Läufen, Last der Maschine etwa 3.

| Programm | ohne `--flow` | mit `--flow=explicit` |
|---|---:|---:|
| `mp3_player.lyx` | 90 ms | 200 ms |
| `test_aes_vector.lyx` | 100 ms | 210 ms |
| `test_redis_all_ops.lyx` | 1240 ms | 6960 ms |
| `test_redis_setget.lyx` | 70 ms | 200 ms |
| `test_aes_debug.lyx` | 100 ms | 210 ms |

Der Speicherbedarf beim Bauen stieg bei diesen Programmen um höchstens 9 MB.
Die Programme erhielten für die Messung einen gekennzeichneten Typ.
