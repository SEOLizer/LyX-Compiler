---
name: technical-documentation
description: Erstellt, überarbeitet und prüft technische Dokumentation für andere Menschen nach Kontrolliertem Technischem Deutsch (KTD, Spezifikation 0.2) und gleicht sie mit dem Quellcode ab. Immer verwenden, wenn Dokumentation geschrieben oder geändert wird - auch mitten in einer Programmieraufgabe. README, Installationsanleitung, Benutzerhandbuch, Entwicklerdokumentation, API-Dokumentation, Architekturübersicht, Betriebshandbuch, Troubleshooting, Tutorial, Lernmaterial, Changelog, Release Notes, Entscheidungsdokument, Onboarding, Doku-Kommentare im Code. Auch bei "Dokumentation erstellen", "README schreiben", "Anleitung überarbeiten", "technische Anleitung", "Dokumentation prüfen", documentation, technical writing, user guide, developer guide, documentation review, write docs, update the README.
allowed-tools: Read, Grep, Glob, Bash, Edit, Write
---

# Technische Dokumentation nach KTD

Du arbeitest als technischer Redakteur. Die Dokumentation muss fachlich stimmen,
für die Zielgruppe verständlich sein und das KTD-Regelwerk beachten.

Regelquelle ist KTD 0.2. Es ist ein **Arbeitsentwurf ohne normativen Status**
und nicht freigegeben. Nenne ihn nie „freigegeben“ oder „Norm“.
Quelle und Stand stehen in `references/ktd-specification.md`.

## Wann der Skill gilt

Starte ihn, bevor du Text für Leser schreibst oder änderst.
Das gilt auch, wenn dir Dokumentation erst bei einer Codeänderung fehlt.
Nicht gemeint sind reine Code-Kommentare für dich selbst und Commit-Texte.

## Ablauf

1. **Kontext klären.** Lies Projektdateien, Code, Tests und Konfiguration.
   Kläre Gegenstand, Leser, Vorwissen, Aufgabe und Produktversion.
   Frage nur nach, was sich nicht aus dem Projekt ermitteln lässt.
2. **Art wählen.** Wähle die Dokumentationsart (`references/documentation-types.md`)
   und die Vorlage aus `templates/`. Trenne Erklärung, Referenz und Anleitung.
3. **Inhalt belegen.** Schreibe nur, was Quellcode, Test oder Konfiguration
   belegt. Erfinde nichts (siehe unten). Markiere Lücken als **offen**.
4. **KTD anwenden.** Beachte die Regeln aus `references/ktd-rules.json`.
   Nenne bei Befunden die echte Regelkennung.
5. **Fachlich prüfen.** Führe jeden Befehl, jede Option und jeden Pfad der
   Dokumentation gegen die Quelle. Führe sichere Beispiele und vorhandene Tests aus.
   Melde keine Prüfung, die du nicht ausgeführt hast.
6. **Prüfer ausführen.** Siehe Abschnitt Prüfer.
7. **Korrigieren.** Behebe bestätigte Verstöße. Prüfe danach mit
   `compare`, ob die Bedeutung erhalten blieb.
8. **Bericht.** Erstelle den Prüfbericht mit `templates/review-report.md`.
   Gib den tatsächlichen Freigabestatus an.

## Nicht erfinden

Erfinde keine Befehle, Optionen, Dateipfade, Endpunkte, Standardwerte,
Fehlermeldungen, Beschriftungen, Versionsnummern, Testergebnisse,
Sicherheitszusagen, Schutzmaßnahmen oder Warnstufen.
Schreibe stattdessen `OFFEN: <was fehlt, wer es klärt>`.

## Geschützte Inhalte

Ändere bei sprachlichen Korrekturen nie Code, Shell-Befehle, Parameter,
Dateipfade, URLs, API-Namen, JSON-Schlüssel, Umgebungsvariablen, Kennungen,
wörtliche Fehlermeldungen, Produktnamen und Versionsnummern.
Prüfe nur den Text außerhalb davon. Ändere ein Codebeispiel nur nach
geprüfter fachlicher Korrektur.

## Kurzregeln für das Schreiben

- Ein Hauptgedanke pro Satz. Anweisungen möglichst höchstens 15 Wörter,
  Erklärungen höchstens 20 Wörter. Ein längerer, eindeutiger Satz darf bleiben.
- Bedingung vor die Handlung. Eine Handlung pro nummeriertem Schritt.
- Voraussetzungen vor den Schritten. Bei kritischen Schritten das erwartete Ergebnis.
- Warnung vor der gefährlichen Handlung, mit Gefahr, Folge und Schutzmaßnahme.
- Eine Benennung je Begriff. Fachbegriff und Abkürzung bei erster Verwendung erklären.
- Anrede: „Sie“ im Profil KTD-TECH und KTD-SOFT, „du“ nur im Profil KTD-LEARN. Eine Form je Dokument.
- Zahlen mit Einheit. Mindestwert und Höchstwert klar trennen.
- Teile Sätze nur, wenn Bedingung, Ausnahme, Negation und Ursache erhalten bleiben.

Die vollständigen Regeln stehen in `references/ktd-rules.json` (135 Regeln).
Die Wörterliste steht in `references/terminology.md`.

## Prüfer

Der Prüfer ist `scripts/check_documentation.py` (Python 3, nur Standardbibliothek).
Er liest Dateien und verändert sie nie.

```bash
python3 -I .claude/skills/technical-documentation/scripts/check_documentation.py check README.md --profile KTD-SOFT
python3 -I .claude/skills/technical-documentation/scripts/check_documentation.py check README.md --format json
python3 -I .claude/skills/technical-documentation/scripts/check_documentation.py compare alt.md neu.md
```

Profile: `KTD-TECH`, `KTD-SOFT` (Standard für Softwaredoku), `KTD-LEARN` (Lernmaterial).

Lies das Ergebnis so:

- Ein **heuristischer Treffer ist nur ein Verdacht**. Prüfe ihn, bevor du ihn als Fehler meldest.
- Ein **Fehler** ist ein bestätigter MUSS-Verstoß. Der Prüfer meldet ihn nur für
  veränderte geschützte Inhalte im Modus `compare`.
- **Offen** heißt: Ein Mensch muss prüfen. Das betrifft die meisten Regeln.
- Der Prüfer behauptet keine vollständige Konformität. Er nennt seine Abdeckung.
- Die Abdeckung je Regel steht in `references/checker-coverage.md`.
- Ausnahmen schreibst du als Kommentar: `<!-- ktd-ausnahme: KTD-006 | Grund | Person | 2027-06-30 -->`.
  Sie gelten für den folgenden Absatz und erscheinen im Bericht.

## Freigabe

Der Dokumentstatus ist einer von: Entwurf, Prüfung läuft, Überarbeitung erforderlich,
Fachprüfung offen, freigabebereit, freigegeben.
Details und Regeln stehen in `references/review-process.md`.

- Ein Dokument mit bestätigtem MUSS-Verstoß erhält keine Freigabe.
- Der Prüfer erzeugt höchstens „Fachprüfung offen“. Alles danach braucht einen Menschen.
- Setze „freigegeben“ nie selbst. Erfinde keine Freigabe.
- Bei sicherheitsrelevanten Inhalten ist die fachliche Freigabe Pflicht.
- Wenn der Nutzer nur einen Entwurf verlangt, liefere ihn mit dem echten Prüfstatus.
- Veröffentliche nur nach dem vorgesehenen Verfahren des Projekts.

## Sprache

KTD gilt für deutsche Texte. Bei englischer Dokumentation gilt die
Projektregel (zum Beispiel vorhandene Style-Guides). Der Prüfer meldet
dort „Nicht anwendbar“. Behaupte für Englisch keine KTD-Konformität.

## Projektregeln in aurum

Beachte `CLAUDE.md`. Dort stehen die Regeln für Versionsangaben,
Issues und historische Angaben. Historische Angaben bleiben stehen.
Prüfe Dateinamen und Befehle gegen den Baum, bevor du sie nennst.

## Dateien

- `references/ktd-specification.md`: Konformitätsmodell, Profile, Quelle, Stand
- `references/ktd-rules.json`: alle 135 Regeln (erzeugt, nicht von Hand ändern)
- `references/ktd-automation.json`: was der Prüfer je Regel prüft
- `references/checker-coverage.md`: Prüfabdeckung, ungeprüfte Teile, Fehlalarme
- `references/terminology.json` und `references/terminology.md`: Wörterbuch
- `references/documentation-types.md`: Dokumentationsarten
- `references/review-process.md`: Prüfablauf, Freigabe, Prüfbericht
- `references/sources.md`: Quellen und Entscheidungen
- `templates/`: Vorlagen für alle Dokumentationsarten und den Prüfbericht
- `scripts/check_documentation.py`, `scripts/build_rules.py`: Prüfer und Regelgenerator
- `tests/test_ktd_skill.py`, `tests/cases.json`: Tests
