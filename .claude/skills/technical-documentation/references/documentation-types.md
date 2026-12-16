# Dokumentationsarten

Wähle die Art nach dem Zweck des Lesers. Trenne vier Arten von Inhalt und mische sie nicht in einem Absatz:

- **Anleitung:** Der Leser will eine Aufgabe erledigen. Nummerierte Schritte.
- **Erklärung:** Der Leser will etwas verstehen. Fließtext mit Begründung.
- **Referenz:** Der Leser schlägt etwas nach. Tabellen und Listen, vollständig und knapp.
- **Lernmaterial:** Der Leser soll etwas können. Lernziel, Beispiel, Übung, Lösung.

| Art | Zweck | Vorlage | Quellen für die Fachprüfung |
|---|---|---|---|
| `README` | Überblick und Einstieg | `templates/readme.md` | Makefile, Quellbaum, Tests |
| Installationsanleitung | Software lauffähig machen | `templates/installation.md` | Build-Dateien, Skripte, CI |
| Benutzerhandbuch | typische Aufgaben ausführen | `templates/user-guide.md` | Programmverhalten, Hilfeausgabe |
| Entwicklerdokumentation | Aufbau, Build, Tests, Erweiterung | `templates/developer-guide.md` | Quellcode, Tests, Makefile |
| Troubleshooting | Probleme erkennen und lösen | `templates/troubleshooting.md` | Fehlermeldungen im Code, Tests |
| Lernmaterial | Können aufbauen | `templates/learning-material.md` | Beispiele ausführen |
| Prüfbericht | Ergebnis der Prüfung | `templates/review-report.md` | Prüferausgabe |

Weitere Arten (API-Dokumentation, Architekturübersicht, Betriebshandbuch, Changelog,
Release Notes, Entscheidungsdokument, Onboarding) nutzen die Bausteine der Vorlagen.
Ein Changelog nennt je Eintrag Version, Datum und die tatsächliche Änderung.
Ein Entscheidungsdokument nennt Kontext, Optionen, Entscheidung, Folgen und offene Punkte.

## Pflichtbausteine je Art

- **README:** Zweck, Funktionsumfang, Voraussetzungen, Installation, Schnellstart,
  Konfiguration, Beispiele, Tests, weiterführende Dokumentation. Lass Bausteine weg, die nicht passen.
- **Installation:** Ziel, unterstützte Umgebung, Voraussetzungen, erforderliche Rechte,
  Schritte, erwartetes Ergebnis, Funktionsprüfung, bekannte Fehlerfälle.
- **Benutzerhandbuch:** Zielgruppe, Voraussetzungen, typische Aufgaben, Schrittfolgen,
  erwartete Ergebnisse, Fehlerfälle.
- **Entwicklerdokumentation:** Architektur, Komponenten, Schnittstellen, Entwicklungsumgebung,
  Build, Tests, Erweiterungspunkte, bekannte Grenzen.
- **Troubleshooting:** beobachtbares Problem, mögliche Ursachen (als Vermutung gekennzeichnet),
  überprüfbare Diagnose, bestätigte Lösung, Prüfung des Ergebnisses.
- **Lernmaterial:** Lernziel, Vorwissen, Erklärung, konkretes Beispiel, Übungsaufgabe,
  überprüfbares Ergebnis, getrennte Lösung, Hilfen bei typischen Fehlern.

## Dokumentation im Quellcode

Kommentare für Menschen (Modulkopf, öffentliche Schnittstelle) folgen denselben Regeln.
Kommentare, die nur den Code erklären, brauchen keine Vorlage.
Lies vor dem Schreiben die Kommentarkonventionen der Sprache im Projekt.
