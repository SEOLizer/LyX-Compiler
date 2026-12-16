# Prüfablauf, Freigabe und Prüfbericht

## Ablauf

1. Profil und Produktversion festlegen (Autor).
2. Prüfer ausführen und fachlich prüfen (Schritte 5 und 6 im Skill).
3. Befunde bearbeiten. Bestätigte Verstöße beheben, Fehlalarme begründen, Ausnahmen dokumentieren.
4. Bedeutung vergleichen: `compare ORIGINAL ÜBERARBEITET`. Merkmalsvergleich ersetzt keine Prüfung.
5. Fachverantwortliche bestätigen technische Aussagen und Sicherheitsangaben.
6. Die Redaktion gibt die geprüfte Version frei.

Eine Änderung am Text macht frühere Freigaben der betroffenen Stelle ungültig.

## Dokumentstatus

| Status | Bedeutung | Wer setzt ihn |
|---|---|---|
| Entwurf | Text liegt vor, Prüfung noch nicht gelaufen | Autor oder Skill |
| Prüfung läuft | Prüfer und fachlicher Abgleich laufen | Skill |
| Überarbeitung erforderlich | bestätigter MUSS-Verstoß oder falsche Aussage | Skill |
| Fachprüfung offen | keine bestätigten Fehler, aber redaktionelle oder fachliche Prüfung fehlt | Skill |
| Freigabebereit | alle Prüfungen erledigt, Freigabe steht noch aus | Mensch |
| Freigegeben | Person, Datum und Entscheidung sind protokolliert | Mensch |

Der Prüfer gibt nur „Überarbeitung erforderlich“ oder „Fachprüfung offen“ aus.
Der Skill setzt „Freigabebereit“ und „Freigegeben“ nie selbst.
Eine technische Prüfung ersetzt keine redaktionelle oder fachliche Freigabe.
Bei bestätigten MUSS-Verstößen gibt es keine Freigabe.
Bei sicherheitsrelevanten Änderungen ist die fachliche Freigabe Pflicht (KTD-117).
Fehlende Nachweise und ungeklärte Aussagen bleiben offen.

## Fachprüfung (Abgleich mit der Implementierung)

Prüfe, soweit möglich:

- Stimmen Befehle, Parameter, Dateinamen, Pfade, Standardwerte?
- Stimmen Voraussetzungen, Versionen, Abhängigkeiten, Berechtigungen?
- Stimmen Ausgaben und Fehlermeldungen wörtlich?
- Ist jede beschriebene Funktion implementiert?
- Lässt sich jedes Beispiel sicher ausführen? Führe es nur aus, wenn es nichts zerstört.
  Nutze ein Wegwerf-Verzeichnis und für speicherintensive Läufe `ulimit -v`.

Halte je Aussage fest, womit du sie belegt hast (Datei und Zeile, Testlauf).
Eine nicht belegte Aussage bleibt „offen“.

## Ausnahmen

Eine Ausnahme enthält Regelkennung, Textstelle, Begründung und Geltungsbereich.
Dazu kommen die verantwortliche Person und ein Termin für Ablauf oder Überprüfung. Der Prüfer liest sie aus dem Kommentar
`<!-- ktd-ausnahme: KTD-006 | Begründung | Person | 2027-06-30 -->` für den folgenden Absatz.
Eine Ausnahme ohne Begründung unterdrückt nichts. Eine abgelaufene Ausnahme unterdrückt ebenfalls nichts.

## Fehlalarme (KTD-135)

Erfasse je Fehlalarm Regelkennung, Regelversion, Text, Begründung und Entscheidung im Prüfbericht.
Ändere eine Regel oder die Schwelle erst, wenn der Fehlalarm im Testkorpus wiederkehrt.
Ergänze dann in `tests/cases.json` einen mehrdeutigen Fall.

## Prüfbericht

Vorlage: `templates/review-report.md`. Pflichtangaben: Dokument, geprüfte Version, KTD-Version,
Profil, Terminologieversion, Datum, ausgeführte Prüfungen, Fehler, Warnungen, offene Prüfungen,
Ausnahmen, Freigabestatus. Je Fund: Regel, Fundstelle, Status, Text, Begründung, Vorschlag, Prüfverfahren
und mögliche Bedeutungsänderung.
Übernimm die Prüfabdeckung aus dem Prüferbericht (`coverage`) wörtlich. Schreibe nie „KTD-konform“.
