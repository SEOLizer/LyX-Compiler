# Freigabeprüfung für Belegberichte (#3756)

Die Freigabeprüfung entscheidet, ob Sie ein Erzeugnis mit seinem Belegbericht freigeben dürfen.
Den Belegbericht `lyx.evidence/1.0` beschreibt `docs/edp-rahmen.md` Abschnitt 8.
Die fortlaufende Integration (CI) ruft dafür `tools/evidence_check.py` auf.
`lyxc` selbst hat keinen Schalter `--evidence-check`.

Status: Entwurf, Fachprüfung offen.

## Voraussetzungen

- `python3`
- derselbe `lyxc` und dieselben Quellen wie beim Bau
- der Bericht aus `--evidence-report` und das Erzeugnis
- eine Richtlinie als Datei im Format JSON

## Entwicklungsprofil

```bash
python3 tools/evidence_check.py bericht.json app
```

Der Prüfer prüft Schema und Artefakthash. Er nennt jede offene Verpflichtung mit `OFFEN`.
Er gibt nichts frei.

## Release-Profil

```bash
python3 tools/evidence_check.py bericht.json app --release richtlinie.json -- ./lyxc app.lyx --std-path=.
```

Hinter `--` steht die Bauzeile mit denselben Schaltern wie beim Bau.
Lassen Sie `-o` und die Berichtsschalter weg. Der Prüfer setzt beide selbst.
Er übersetzt in ein leeres Verzeichnis und vergleicht Bericht und Erzeugnis mit diesem Neubau.
Das Erzeugnis, das Sie prüfen, verändert er nicht.

Mit `--timeout <Sekunden>` begrenzen Sie den Neubau. Der Standardwert ist 600.

| Erste Zeile | Exit-Code | Bedeutung |
|---|---|---|
| `OK <Hash> (n Ausnahme(n))` | 0 | freigegeben |
| `GESPERRT` | 1 | nicht freigegeben, die Gründe folgen |
| `ERROR` | 2 | der Prüfer konnte nicht arbeiten |

## Richtlinie

```json
{
  "target_profile": "linux-x86_64",
  "required": ["app.f/no_heap"],
  "accepted_assumptions": [
    {"text": "Deskriptoren 0, 1 und 2 gehoeren zur Umgebung", "owner": "Betrieb", "source": "docs/cdc-effekte.md"}
  ],
  "exceptions": [
    {"id": "app.g/stack_limit", "owner": "Team A", "reason": "am Gerät gemessen", "expires": "2027-03-31"}
  ]
}
```

| Schlüssel | Pflicht | Bedeutung |
|---|---|---|
| `target_profile` | ja | Zielname, der im Bericht stehen muss |
| `required` | ja | Kennungen, die der Bericht enthalten muss. Sie gelten als hart. |
| `accepted_assumptions` | nein | Annahmen, denen Sie zustimmen. Text, `owner` und `source` müssen übereinstimmen. |
| `exceptions` | nein | befristete Ausnahmen |

Ein anderer Schlüssel ist ein Fehler.

Die Liste `required` schützt davor, dass jemand einen Vertrag aus der Quelle entfernt.
Der Neubau allein erkennt das nicht.

## Regeln

Eine Verpflichtung ist hart, wenn `enforcement` nicht `information` ist.
Eine harte Verpflichtung gilt als erfüllt, wenn alle drei Punkte zutreffen:

- Der Status ist `PASS`.
- Die Nachweisart ist `STATIC_PROOF`, `STATIC_BOUND`, `EXACT_ARTIFACT` oder `EXHAUSTIVE`.
- Der Bericht nennt eine Belegreferenz.

`TESTED`, `MEASURED`, `ESTIMATED` und `ASSUMED` erfüllen keine harte Schranke.
Jede Annahme einer erfüllten Verpflichtung muss in `accepted_assumptions` stehen.

## Ausnahmen

Eine Ausnahme braucht `id`, `owner`, `reason` und `expires` (Format `JJJJ-MM-TT`).
`id` ist eine vollständige Kennung ohne Platzhalter.
Nach dem Ablaufdatum sperrt die Ausnahme die Freigabe.

Der Prüfer weist eine Ausnahme mit `AUSNAHME` aus. Der Status bleibt, er wird nicht zu `PASS`.
Eine Ausnahme gilt nicht für `FAIL`, `ERROR` und `STALE`.
Sie hebt keinen veralteten, veränderten oder synthetischen Bericht auf.

## Meldungen

| Code | Grund | Abhilfe |
|---|---|---|
| `LYX-EVID-004` | Verpflichtung offen, Nachweisart zu schwach oder Zeitlimit | Nachweis herstellen oder Ausnahme eintragen |
| `LYX-EVID-005` | Bericht veraltet oder falsches Zielprofil | neu bauen |
| `LYX-EVID-006` | Bericht weicht vom Neubau ab | den Bericht aus dem Bau verwenden |
| `LYX-EVID-007` | Bericht trägt `synthetic` | einen echten Bericht verwenden |
| `LYX-EVID-008` | Annahme nicht akzeptiert | prüfen und in die Richtlinie aufnehmen |
| `LYX-EVID-009` | Ausnahme ungültig oder abgelaufen | Ausnahme neu entscheiden |
| `LYX-EVID-010` | verlangte Verpflichtung fehlt oder Pflichtliste fehlerhaft | Vertrag in der Quelle und Richtlinie prüfen |
| `LYX-EVID-011` | Nachrechnung widerspricht dem Bericht | Compilerfehler melden |

## FDC-Pflichten (#3774)

Jede Verpflichtung `fdc_*` trägt im Bericht den Block `fdc` in der Version `lyx.fdc/1`.
Der Block enthält Modellname, Eingaben mit Bereich, Annahmen, Klausel, Zeuge und Reaktionstabelle.

Ein Bericht mit FDC-Pflichten braucht in der Richtlinie einen Abschnitt `fdc`:

```json
"fdc": {"version": "pilot-1",
        "obligations": [{"id": "c.fits/fdc_ensures_1", "evidence": ["EXHAUSTIVE", "STATIC_PROOF"]}]}
```

Die Liste liegt in der Versionsverwaltung. Wer sie prüft, soll nicht der Autor der Änderung sein.
Der Prüfer sperrt die Freigabe in diesen Fällen:

- Die Liste ist leer, oder sie fehlt.
- Eine Pflicht steht doppelt in der Liste.
- Der Bericht enthält eine Pflicht, die nicht in der Liste steht.
- Eine Pflicht der Liste fehlt im Bericht.
- Eine Pflicht hat eine Belegart, die ihr Eintrag nicht nennt.

Für FDC-Pflichten gibt es keine Ausnahme. `--freigabe` weist Berichte mit FDC-Pflichten ab.

Der Prüfer rechnet `fdc_domain`, `fdc_trigger_<n>` und `fdc_reactions` selbst nach (`LYX-EVID-011` bei Widerspruch).
Alle anderen FDC-Pflichten brauchen den Funktionsrumpf. Für sie rechnet nur `lyxc`.
Der Prüfer nennt diese Kennungen als gemeinsame Abhängigkeit.

Der Kopf `compiler` nennt in `build_id` eine Kennung des laufenden `lyxc`. Ein anderer Build gleicher Version macht den Bericht `STALE`.
`lyxc` hält keinen Zwischenspeicher für Nachweise. Den Schlüssel aus dem Konzept 7.3 ersetzt der Vergleich mit dem Neubau:
Compiler, Schalter, Zielprofil, Quellen, Testbeschreibung und Erzeugnis.
Eine `.lyu` ohne Objektcode baut auf x86-64 nicht. Dann entsteht kein Bericht.

Test: `tests/fdc_pflichten_3774_test.sh`.

## `--explain-contract` (#3758)

```bash
lyxc app.lyx -o app --explain-contract calculate
```

Der Name ist `calculate` oder `app.calculate`, bei Methoden `Klasse.methode`.
`lyxc` nennt je Vertrag Kennung, Status, Grund, Aufrufpfad, Abhilfe und Annahmen.
Offene Verpflichtungen tragen `LYX-EVID-004`.
Die Ausgabe erscheint auch, wenn der Bau an einem Vertrag scheitert.
Bricht der Bau früher ab, nennt `lyxc` als Grund, dass keine Prüfung gelaufen ist.

Sind mehrere harte Verpflichtungen offen, listet `lyxc` sie gemeinsam.
Die Liste ist nicht als minimale Konfliktmenge nachgewiesen.
Eine Zahl ohne `PASS` heißt „gefordert“ oder „ermittelter Wert, keine garantierte Grenze“.

## `@verified` (#3758)

```lyx
@verified("lyx.effekte@1")
fn calculate(a: int64): int64 { return a + 1; }
```

`@verified` gilt an Funktionen und Methoden und verlangt ein benanntes Profil.
Ohne Profil oder mit unbekanntem Profil meldet `lyxc` `LYX-EVID-003`.

| Profil | Ausgelöste Verpflichtungen |
|---|---|
| `lyx.effekte@1` | `no_heap`, `no_network` |

Das Profil löst keine neuen Prüfarten aus. Der Bericht enthält je ausgelöster Prüfung eine eigene Verpflichtung.
Dazu kommt ein Eintrag `verified`. Sein Feld `domain` nennt Profil und Kennungen.
Er hat den Status `UNPROVEN` und die Durchsetzung `information`. Er ist kein Gesamtnachweis.

## Grenzen

- Es gibt keine Signaturkette. Wer Quellen, Compiler und Richtlinie ändern darf, bestimmt das Ergebnis.
- Der Neubau beweist, dass der Bericht zu Quellen und Compiler passt. Er prüft den Compiler nicht.
  Siehe `docs/edp-vertrauensbasis.md`.
- Die Zeilen `capabilities` je Unit sind immer `UNPROVEN` (#3680).
  Ein Programm mit `@capabilities` braucht dafür Ausnahmen.
- `--freigabe <Version>` (#3736) prüft nur den Bericht ohne Neubau. Er erkennt keine Fälschung.
