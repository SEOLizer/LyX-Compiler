# Prüfabdeckung des Prüfers

Erzeugt mit `check_documentation.py coverage --markdown` aus `references/ktd-automation.json`.
Nicht von Hand ändern. Regeltexte stehen in `references/ktd-rules.json`.

## KTD-004 (SOLL, H)

Vermeide verschachtelte Nebensätze.

- Ergebnis: Warnung, Verfahren: heuristisch
- Geprüft: Sätze mit mindestens zwei Nebensatzsignalen (Subjunktionen wie wenn, falls, dass, weil; Relativpronomen nach Komma).
- Ungeprüft: Echte Satzstruktur. Es gibt keinen Parser. Eingebettete Nebensätze ohne Signalwort bleiben unerkannt.
- Mögliche Fehlalarme: Zwei Bedingungen, die bewusst nebeneinander stehen. Aufzählungen mit „bis“ als Präposition.

## KTD-006 (SOLL, D/R)

Prüfe Anweisungssätze mit mehr als 15 Wörtern.

- Ergebnis: Warnung, Verfahren: heuristisch
- Geprüft: Anweisungssätze mit mehr als 15 Token (Tokenisierung nach Spezifikation 4.1). Als Anweisung gilt ein Satz in einem nummerierten Schritt oder ein Satz der Form „<Verb>en Sie …“.
- Ungeprüft: Anweisungen in anderer Form (zum Beispiel Infinitiv oder „Sie müssen …“). Ob der Satz gut verständlich ist.
- Mögliche Fehlalarme: Lange, aber eindeutige Sätze dürfen nach 4.1 bleiben. Sätze mit vielen Zahlen.

## KTD-007 (SOLL, D/R)

Prüfe Erklärungssätze mit mehr als 20 Wörtern.

- Ergebnis: Warnung, Verfahren: heuristisch
- Geprüft: Alle übrigen Sätze (Erklärungen) mit mehr als 20 Token. Überschriften, Tabellen und Codeblöcke zählen nicht.
- Ungeprüft: Verständlichkeit. Sätze in Tabellenzellen.
- Mögliche Fehlalarme: Fachlich notwendige lange Sätze (KTD-126, Vorrang der Eindeutigkeit).

## KTD-008 (SOLL, H/R)

Stelle eine kurze Bedingung möglichst vor die Handlung.

- Ergebnis: Hinweis, Verfahren: heuristisch
- Geprüft: Anweisungssätze, in denen eine Bedingung (wenn, falls, sobald, sofern) hinter der Handlung steht.
- Ungeprüft: Ob die Bedingung kurz ist. Ob die Umstellung die Bedeutung erhält.
- Mögliche Fehlalarme: Nachgestellte Bedingungen, die fachlich nur eine Zusatzinformation sind.

## KTD-012 (MUSS, D/R)

Verwende für denselben Gegenstand die freigegebene Benennung.

- Ergebnis: Hinweis, Verfahren: deterministisch
- Geprüft: Prüfbedürftige Alternativen aus dem Wörterbuch (zum Beispiel „Account“ statt „Benutzerkonto“). Nur Hinweis, weil das Wörterbuch ein nicht freigegebener Vorschlag ist.
- Ungeprüft: Synonyme außerhalb des Wörterbuchs. Flexion getrennter Verben („loggen Sie sich ein“).
- Mögliche Fehlalarme: Zitate, Produktbezeichnungen und eingeführter Fachjargon.

## KTD-017 (MUSS, D/R)

Führe unbekannte Abkürzungen bei der ersten Verwendung ein.

- Ergebnis: Warnung, Verfahren: heuristisch
- Geprüft: Wörter aus 2 bis 6 Großbuchstaben, die weder im Dokument eingeführt sind (Muster „Langform (ABK)“ oder „ABK (Langform)“) noch in der Liste bekannter Abkürzungen stehen.
- Ungeprüft: Ob die Zielgruppe die Abkürzung kennt. Abkürzungen mit Kleinbuchstaben oder Punkten.
- Mögliche Fehlalarme: Konstanten, Dateiendungen und Namen in Großbuchstaben, die nicht als Code ausgezeichnet sind.

## KTD-020 (SOLL, D/R)

Vermeide wechselnde Synonyme für dieselbe Funktion.

- Ergebnis: Warnung, Verfahren: deterministisch
- Geprüft: Bevorzugte Benennung und prüfbedürftige Alternative kommen im selben Dokument vor (wechselnde Synonyme).
- Ungeprüft: Wechsel zwischen Synonymen, die nicht im Wörterbuch stehen.
- Mögliche Fehlalarme: Bewusste Gegenüberstellung in einer Terminologietabelle.

## KTD-021 (SOLL, H/R)

Verwende Aktiv, wenn der Akteur für das Verständnis wichtig ist.

- Ergebnis: Hinweis, Verfahren: heuristisch
- Geprüft: Vorgangspassiv (wird/werden/wurde + Partizip im selben Satz).
- Ungeprüft: Ob der Akteur für das Verständnis wichtig ist.
- Mögliche Fehlalarme: Zustandspassiv, Futur mit Partizip als Adjektiv, Passiv bei unwichtigem Akteur.

## KTD-025 (SOLL, H)

Löse unnötige Nominalisierungen auf.

- Ergebnis: Warnung, Verfahren: heuristisch
- Geprüft: Nominalisierung mit Funktionsverb („Die Durchführung der Prüfung erfolgt …“, „findet statt“, „wird vorgenommen“).
- Ungeprüft: Andere Nominalisierungen.
- Mögliche Fehlalarme: Feststehende Ausdrücke der Fachsprache.

## KTD-027 (MUSS, R)

Erhalte notwendige Verneinungen und deren Geltungsbereich.

- Ergebnis: Warnung, Verfahren: heuristisch, nur Modus compare
- Geprüft: Nur Modus compare: Anzahl der Verneinungen (nicht, kein, nie, nur, ohne) unterscheidet sich.
- Ungeprüft: Geltungsbereich der Verneinung.
- Mögliche Fehlalarme: Umformulierung mit gleicher Bedeutung.

## KTD-028 (MUSS, H/R)

Unterscheide Pflicht, Empfehlung und Möglichkeit.

- Ergebnis: Hinweis, Verfahren: heuristisch
- Geprüft: „kann/können … werden“ (Möglichkeit im Passiv, Fall aus Kapitel 8).
- Ungeprüft: Alle übrigen Modalverben. Ob eine Pflicht gemeint ist.
- Mögliche Fehlalarme: Echte Möglichkeiten.

## KTD-029 (SOLL, H/R)

Vermeide unklare Konjunktivformen in Anweisungen.

- Ergebnis: Warnung, Verfahren: heuristisch
- Geprüft: Konjunktivformen (sollte, könnte, würde, dürfte, müsste) in Anweisungssätzen; in Erklärungen als Hinweis.
- Ungeprüft: Konjunktiv ohne diese Formen.
- Mögliche Fehlalarme: Höfliche Einleitungen, Bedingungssätze im Konjunktiv.

## KTD-035 (SOLL, H/R)

Prüfe schwer lesbare Komposita und löse sie bei Bedarf auf.

- Ergebnis: Hinweis, Verfahren: heuristisch
- Geprüft: Wörter mit mindestens 24 Buchstaben (Kompositum-Verdacht).
- Ungeprüft: Kürzere, trotzdem schwer lesbare Komposita.
- Mögliche Fehlalarme: Offizielle Bezeichnungen und Produktnamen.

## KTD-036 (MUSS, D/R)

Erhalte technische Kennungen und Produktnamen unverändert.

- Ergebnis: Hinweis, Verfahren: deterministisch
- Geprüft: Dateinamen, Pfade, Aufrufe mit Klammern und Kennungen mit Unterstrich im Fließtext: Hinweis, wenn sie nicht als Code ausgezeichnet sind. Geschützte Bereiche zählen als ein Token und werden nie verändert. Im Modus compare Fehler, wenn sich ein geschützter Bereich ändert.
- Ungeprüft: Ob die Kennung fachlich stimmt (Abgleich mit dem Quellcode gehört zur Fachprüfung).
- Mögliche Fehlalarme: Wörter mit Schrägstrich wie „und/oder“ oder „Ein-/Ausgabe“.

## KTD-040 (MUSS, D/R)

Kennzeichne Befehle, Code und Pfade eindeutig.

- Ergebnis: Warnung, Verfahren: deterministisch
- Geprüft: Zeilen im Fließtext, die mit „$ “ oder einem bekannten Befehlswort (git, make, sudo, apt, npm, pip, cd, rm, curl, docker, systemctl, python3) beginnen und weder in einem Codeblock noch eingerückt stehen.
- Ungeprüft: Befehle mitten im Satz ohne Auszeichnung.
- Mögliche Fehlalarme: Sätze, die zufällig mit einem Befehlswort beginnen.

## KTD-042 (MUSS, D/R)

Nummeriere Schritte mit verbindlicher Reihenfolge.

- Ergebnis: Warnung, Verfahren: deterministisch
- Geprüft: Nummerierte Listen mit Lücke oder Rücksprung in der Nummerierung. Aufzählungen mit Reihenfolgewörtern (zuerst, danach, anschließend) ohne Nummerierung als Hinweis.
- Ungeprüft: Ob die Reihenfolge fachlich verbindlich ist.
- Mögliche Fehlalarme: Bewusst neu beginnende Listen im selben Abschnitt.

## KTD-051 (MUSS, D/R)

Platziere erforderliche Warnungen vor der gefährlichen Handlung.

- Ergebnis: Warnung, Verfahren: heuristisch
- Geprüft: Schritte mit gefährlicher Handlung (löschen, formatieren, überschreiben, zurücksetzen, deinstallieren; im Code rm -rf, DROP TABLE, --force, git reset --hard, mkfs, dd if=). Warnung fehlt oder steht erst hinter der Handlung.
- Ungeprüft: Ob die Handlung tatsächlich gefährlich ist. Gefahr, Folge und Schutzmaßnahme (KTD-052 bis KTD-054) bewertet ein Mensch.
- Mögliche Fehlalarme: Harmloses Löschen temporärer Dateien. Warnung in anderer Form als Schlagwort.

## KTD-055 (MUSS, R)

Erhalte alle sicherheitsrelevanten Informationen bei Änderungen.

- Ergebnis: Warnung, Verfahren: heuristisch, nur Modus compare
- Geprüft: Nur Modus compare: Warnwörter (Warnung, Achtung, Vorsicht, Gefahr) fehlen im überarbeiteten Text.
- Ungeprüft: Sicherheitsinhalt ohne Schlagwort.
- Mögliche Fehlalarme: Umbenannte Warnstufen.

## KTD-069 (SOLL, H/R)

Vermeide lange Einschübe in Klammern.

- Ergebnis: Warnung, Verfahren: heuristisch
- Geprüft: Klammern mit mehr als 8 Token Inhalt.
- Ungeprüft: Verschachtelte Klammern.
- Mögliche Fehlalarme: Notwendige Definitionen in Klammern.

## KTD-071 (MUSS, R)

Erhalte die Bedeutung von „und“ sowie „oder“.

- Ergebnis: Warnung, Verfahren: heuristisch, nur Modus compare
- Geprüft: Nur Modus compare: Anzahl von „und“ und „oder“ unterscheidet sich.
- Ungeprüft: Logische Bedeutung.
- Mögliche Fehlalarme: Satzteilung.

## KTD-074 (MUSS, D/R)

Gib bei messbaren Werten die Einheit an.

- Ergebnis: Warnung, Verfahren: heuristisch
- Geprüft: Zahl hinter einem Mengen- oder Zeitsignal (warten, Wartezeit, Timeout, höchstens, mindestens, maximal, bis zu, Größe, Dauer, Intervall) ohne Einheit.
- Ungeprüft: Zahlen ohne Signalwort. Ob die Einheit stimmt.
- Mögliche Fehlalarme: Zählungen („höchstens 3 Versuche“ wird bewusst nicht gemeldet, weil „Versuche“ als Einheit gilt).

## KTD-080 (MUSS, R)

Erhalte den Geltungsbereich von „nur“ und „nicht“.

- Ergebnis: Warnung, Verfahren: heuristisch, nur Modus compare
- Geprüft: Nur Modus compare: Vorkommen von „nur“ unterscheidet sich.
- Ungeprüft: Geltungsbereich.
- Mögliche Fehlalarme: Umformulierung.

## KTD-088 (MUSS, R)

Erkläre Datenverlust vor einer löschenden Aktion.

- Ergebnis: Warnung, Verfahren: heuristisch
- Geprüft: Wie KTD-051 für löschende Handlungen: Hinweis auf Datenverlust fehlt vor dem Schritt.
- Ungeprüft: Ob Daten verloren gehen und ob es eine Sicherung gibt.
- Mögliche Fehlalarme: Löschen ohne Datenverlust.

## KTD-098 (MUSS, R)

Verwende in Lernmaterial konsistente Anredeformen.

- Ergebnis: Warnung, Verfahren: heuristisch
- Geprüft: Nur im Profil KTD-LEARN: Dokument mischt Sie-Formen (Imperativ „… Sie“, Ihr…) und du-Formen (du, dich, dein…).
- Ungeprüft: Wörtliche Zitate in der anderen Anredeform.
- Mögliche Fehlalarme: Zitierte Dialoge.

## KTD-102 (MUSS, R)

Trenne verschiedene Bedeutungen desselben Wortes.

- Ergebnis: Hinweis, Verfahren: heuristisch
- Geprüft: Mehrdeutige Wörter des Wörterbuchs (Schlüssel, Instanz) ohne Zusatz; Anschluss und Port im selben Dokument.
- Ungeprüft: Alle anderen mehrdeutigen Wörter.
- Mögliche Fehlalarme: Zusätze, die der Prüfer nicht erkennt.

## KTD-106 (MUSS, D/R)

Erfasse gesperrte Benennungen mit Ersatz und Kontext.

- Ergebnis: Warnung, Verfahren: deterministisch
- Geprüft: Benennungen mit Status „gesperrt“ im geladenen Wörterbuch. Das mitgelieferte Wörterbuch enthält keine gesperrten Benennungen.
- Ungeprüft: Kontextabhängige Sperren.
- Mögliche Fehlalarme: Zitate.

## KTD-115 (MUSS, D/R)

Schütze Code, Kennungen und wörtliche Zitate vor automatischer Umformulierung.

- Ergebnis: Fehler, Verfahren: deterministisch, nur Modus compare
- Geprüft: Code, Kennungen, URLs und wörtliche Zitate bleiben unverändert: Der Prüfer verändert sie nie. Im Modus compare Fehler, wenn der Vergleich eine Abweichung findet.
- Ungeprüft: Ob eine Änderung fachlich nötig und geprüft ist.
- Mögliche Fehlalarme: Fachlich begründete Korrekturen (müssen redaktionell bestätigt werden).

## KTD-118 (MUSS, D/R)

Dokumentiere begründete Ausnahmen mit Geltungsbereich.

- Ergebnis: Warnung, Verfahren: deterministisch
- Geprüft: Ausnahmen per Kommentar „<!-- ktd-ausnahme: KTD-… | Begründung | verantwortlich | Datum -->“: unterdrückte Funde erscheinen im Bericht unter Ausnahmen. Fehlende Begründung, Person oder Frist und abgelaufene Fristen werden gemeldet.
- Ungeprüft: Ob die Begründung fachlich trägt.
- Mögliche Fehlalarme: Keine.

## KTD-123 (MUSS, R)

Erhalte Bedingungen und Ausnahmen vollständig.

- Ergebnis: Warnung, Verfahren: heuristisch, nur Modus compare
- Geprüft: Nur Modus compare: Bedingungswörter (wenn, falls, sobald, bevor, nachdem, solange, sofern, außer, es sei denn) gehen verloren oder kommen hinzu.
- Ungeprüft: Ob die Bedingung inhaltlich erhalten bleibt.
- Mögliche Fehlalarme: Bedingung durch anderen Satzbau ausgedrückt.

## KTD-130 (MUSS, D/R)

Dokumentiere mögliche Bedeutungsänderungen bei KI-Korrekturen.

- Ergebnis: Hinweis, Verfahren: heuristisch, nur Modus compare
- Geprüft: Nur Modus compare: Der Bericht listet alle möglichen Bedeutungsänderungen als Merkmalsvergleich auf.
- Ungeprüft: Gleichwertigkeit bestätigt nur ein Mensch (Spezifikation 6.3).
- Mögliche Fehlalarme: Siehe die einzelnen Regeln.

## KTD-133 (MUSS, R)

Erhalte Pflicht, Möglichkeit und Empfehlung bei der Überarbeitung.

- Ergebnis: Warnung, Verfahren: heuristisch, nur Modus compare
- Geprüft: Nur Modus compare: Modalverben (muss, soll, darf, kann und Formen) unterscheiden sich.
- Ungeprüft: Imperativ als Pflicht.
- Mögliche Fehlalarme: Gleichwertige Umformulierung.

## KTD-134 (MUSS, D/R)

Erhalte zeitliche Reihenfolgen und Grenzwerte.

- Ergebnis: Warnung, Verfahren: deterministisch, nur Modus compare
- Geprüft: Nur Modus compare: Zahlen mit Einheit, Grenzwörter (höchstens, mindestens, maximal, mehr als, weniger als) und Zeitfolgewörter (vor, nach, zuerst, danach, anschließend) unterscheiden sich.
- Ungeprüft: Zahlenformate (1.000 gegen 1000).
- Mögliche Fehlalarme: Umformatierte Zahlen.

## Nicht anwendbar auf Textprüfung

- KTD-101: Terminologiepflege: gilt für Pflege des Wörterbuchs, nicht für den geprüften Text.
- KTD-103: Terminologiepflege: gilt für Pflege des Wörterbuchs, nicht für den geprüften Text.
- KTD-105: Terminologiepflege: gilt für Pflege des Wörterbuchs, nicht für den geprüften Text.
- KTD-107: Terminologiepflege: gilt für Pflege des Wörterbuchs, nicht für den geprüften Text.
- KTD-108: Terminologiepflege: gilt für Pflege des Wörterbuchs, nicht für den geprüften Text.
- KTD-109: Terminologiepflege: gilt für Pflege des Wörterbuchs, nicht für den geprüften Text.
- KTD-110: Terminologiepflege: gilt vor einer Massenersetzung, nicht für den geprüften Text.
- KTD-111: Werkzeugregel: Eigenschaft des Prüfers, durch tests/test_ktd_skill.py nachgewiesen.
- KTD-112: Werkzeugregel: Eigenschaft des Prüfers, durch tests/test_ktd_skill.py nachgewiesen.
- KTD-113: Werkzeugregel: Eigenschaft des Prüfers, durch tests/test_ktd_skill.py nachgewiesen.
- KTD-116: Werkzeugregel: Eigenschaft des Prüfers, durch tests/test_ktd_skill.py nachgewiesen.
- KTD-119: Werkzeugregel: Testfälle je automatischer Regel stehen in tests/cases.json.
- KTD-135: Prozessregel: Fehlalarme erfasst die Redaktion im Prüfbericht (references/review-process.md).
