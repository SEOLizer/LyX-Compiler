# KTD-Spezifikation: Stand und Konformitätsmodell

## Quelle und Stand

- Quelle: https://doc.seolizer.de/kontrolliertes_technisches_deutsch (Hauptseite und sechs Unterseiten)
- Version: 0.2 vom 16. Dezember 2026
- Status laut Quelle: **Arbeitsentwurf**, ohne normativen Status, nicht freigegeben
- Abruf: 2026-12-16 über die Rohexporte `/_export/raw/...`
- Archiv der Rohquellen: `references/source/` (mit `SHA256SUMS`)
- Ein lokales Regelwerk (`KTD-Spezifikation-*.md`, `KTD-Regeln-*.json`) gibt es im Repository nicht.
  Der Abruf der Website war erfolgreich. Es gibt daher keinen Konflikt zwischen Quellen.

Das Wiki nennt KTD „ein eigenes Projekt“. Es begründet keine Konformität mit DIN, ISO oder ASD-STE100.
Behaupte sie nie.

## Eine Regelquelle

Der Regelkatalog (Kapitel 3, 135 Regeln, KTD-001 bis KTD-135) steht nur in
`references/ktd-rules.json`. Das Skript `scripts/build_rules.py` erzeugt die Datei aus
`references/source/regelkatalog.dokuwiki.txt`. Ein Test prüft, dass beide übereinstimmen.
Ändere die JSON-Datei nie von Hand. Kopiere keine Regeln in andere Dokumente.

## Verbindlichkeit

| Stufe | Bedeutung |
|---|---|
| MUSS | verbindliche Anforderung im gewählten Geltungsbereich |
| SOLL | Empfehlung; Abweichung möglich, bei Bedarf begründen |
| DARF | erlaubte Möglichkeit |
| MUSS NICHT | fehlende Verpflichtung |
| DARF NICHT | Verbot |

Der Katalog 0.2 enthält nur MUSS und SOLL. Weise keiner Regel DARF oder DARF NICHT zu.

## Prüfverfahren

| Kürzel | Verfahren | Aussage |
|---|---|---|
| D | deterministisch | prüfbar anhand definierter Zeichen, Metadaten oder freigegebener Listen |
| H | heuristisch | Verdacht mit möglichem Fehlalarm |
| R | redaktionell | ein Mensch prüft Bedeutung, Kontext oder fachliche Richtigkeit |

„D“ gilt nur für den messbaren Teil einer Regel. Ein heuristischer Treffer ist zunächst eine Warnung.
Ein MUSS-Verstoß gilt erst nach gesicherter Feststellung als Fehler.

## Ergebniszustände

| Zustand | JSON | Bedeutung |
|---|---|---|
| Bestanden | `pass` | gilt nur für tatsächlich geprüfte Anforderungen |
| Fehler | `error` | bestätigter MUSS-Verstoß |
| Warnung | `warning` | möglicher Verstoß oder verletzte SOLL-Regel |
| Hinweis | `note` | optionale Empfehlung |
| Offen | `open` | Prüfung oder Entscheidung fehlt |
| Nicht anwendbar | `not_applicable` | braucht einen dokumentierten Grund |

## Vorrangprinzipien (Kapitel 2.3)

1. Fachliche Richtigkeit hat Vorrang.
   Eine sprachliche Änderung darf keine technische Aussage, Sicherheitsbedingung
   oder Verpflichtungsstufe ändern.
2. Eindeutigkeit hat Vorrang vor Kürze.
3. Nachgewiesenes Verständnis hat Vorrang vor bloßer Regelkonformität.

Bei Konflikten hält die Redaktion Regeln, Grund und Freigabe fest.

## Profile (Kapitel 4)

| Profil | Schwerpunkt | Regeln |
|---|---|---|
| KTD-TECH | technische Produktinformation | allgemeine Regeln und Warnregeln |
| KTD-SOFT | Software und IT | zusätzlich KTD-081 bis KTD-090 |
| KTD-LEARN | Ausbildung | zusätzlich KTD-091 bis KTD-100 und die Softwareregeln |

KTD-101 bis KTD-120 betreffen Terminologie, Prüfer und Redaktionsprozess.
Ein Text ohne entsprechende Inhalte erhält dafür „Nicht anwendbar“.

## Profileinstellungen (Kapitel 4.1)

- Anrede: TECH und SOFT verwenden „Sie“. LEARN darf „du“ verwenden. Eine Form je Dokument.
- Satzlänge: Warnung bei mehr als 15 Wörtern in Anweisungen und mehr als 20 in Erklärungen.
  Die Werte sind laut Quelle **Arbeitshypothesen**.
- Wortzählung: Wort mit Bindestrich = 1 Token, geschützter Bereich = 1 Token, Zahl = 1 Token.
- Terminologie: Jedes Projekt bindet eine konkrete Version ein.
- Warnungen: Signalwörter und Darstellung legen die Produktverantwortlichen fest.
  Der Skill erfindet keine Warnstufen.

## Einsatzgrenzen

Rechtsverbindliche Texte, Sicherheitsfreigaben und branchenspezifische Pflichtangaben
brauchen eine eigene fachliche Prüfung. KTD-LEARN ersetzt keinen Test mit Lernenden.
