# `@preserve_behaviour`: Referenz, Beobachtungen und Prüfgrenzen (#3762)

Dieses Dokument legt fest, womit Lyx ein Verhalten vergleicht.
Es legt auch fest, was als beobachtbar gilt.
Die Umsetzung beschreibt `docs/edp-anleitung.md`.

Status: Entwurf, Fachprüfung offen.

## 1. Referenz

`@preserve_behaviour("v1")` an einer Funktion nennt eine Referenz.
Die Referenz steht in einer Datei im Format JSON.

```json
{"references": {"v1": {
  "commit": "<40 Hexziffern>",
  "source": "src/app.lyx",
  "artifact_sha256": "<64 Hexziffern>",
  "compiler_build_id": "<aus dem Belegbericht>",
  "options": [],
  "reason": "Stand vor dem Umbau",
  "domain": {"calculate": {"a": [0, 255]}}
}}}
```

| Feld | Entscheidung | Grund |
|---|---|---|
| `commit` | volle Commit-Kennung. Branch, Tag und Kurzform weist das Werkzeug ab. | Ein Name kann später auf anderen Inhalt zeigen. |
| `source` | Pfad der Quelle im Repository | Der Vergleich übersetzt die Quelle aus dem Commit. |
| `artifact_sha256` | Hash des Referenzerzeugnisses | Er bindet Quelle, Abhängigkeiten und Compiler. |
| `compiler_build_id` | Compiler der Referenz | Ein anderer Build erzeugt andere Bytes. |
| `options` | Schalter des Referenzbaus | wie oben |
| `reason` | Pflichtfeld, nicht leer | Eine neue Referenz braucht eine Begründung. |
| `domain` | optional: Grenzen je Funktion und Parameter | Ohne Angabe gilt der ganze Typbereich. |

Weicht der neu gebaute Hash ab, ist die Referenz ungültig. Es gibt dann kein Ergebnis.
Eine geänderte Funktion erhält eine neue Referenz mit neuem Namen.

## 2. Beobachtungen

| Beobachtung | Regel |
|---|---|
| Rückgabe | bitgleich |
| Speicher | Ganzzahl-Modulvariablen nach jedem Aufruf |
| Ein- und Ausgabe | die Bytes auf der Standardausgabe |
| Fehler | Exit-Code oder Signal |

Zeiger, Arrays, Strukturen und Klassen als Parameter oder Rückgabe vergleicht Lyx nicht.
Dasselbe gilt für andere Modulvariablen als Ganzzahlen und `bool`.
Die Verpflichtung bleibt dann offen.

## 3. Nichtdeterminismus

Lyx lehnt ihn ab. Der Vergleich prüft die Effekte aus `lyxc --effects`.
Er lehnt auch Aufrufe ab, deren Wert vom Lauf abhängt (`Random`, `getpid`, `sys_get*`).
Die Bezugsseite läuft zweimal. Weichen die Läufe ab, gibt es kein Urteil.
Zulässig sind nur Konsolenausgabe und Speicheranforderung.
Zeit, Zufall, Dateien, Netz, Threads, Prozesse und unbekannte Effekte sperren den Vergleich.

Die Vergleichsprogramme erben die Schalter des Release.
Weichen diese von den `options` der Referenz ab, gibt es kein Urteil.
Der Referenzvergleich läuft nur für x86-64.
Hat eine Seite ein `import`, ist das Ergebnis höchstens `TESTED`.
Zustand und laufabhängige Aufrufe importierter Units sieht das Werkzeug nicht.
Jedes Vergleichsprogramm ist ein eigener Bau mit eigenem Hash (`harness_sha256` in `--json`).

## 4. Grenzfälle

| Fall | Entscheidung |
|---|---|
| Ganzzahlüberlauf | Der umgebrochene Wert ist die Beobachtung. Ein anderer Wert ist eine Abweichung. |
| Gleitkomma | Vergleich der Bitmuster. `-0.0` und `0.0` sind verschieden. Verschiedene `NaN`-Muster sind verschieden. **Noch nicht umgesetzt:** `tools/behaviour_compare.py` lehnt `f32`- und `f64`-Signaturen ab. |
| Rundung | keine Toleranz. Eine gewollte Änderung braucht eine neue Referenz. |
| Fehlerpfad | Ein Abbruch ist eine Beobachtung. Exit-Code oder Signal müssen gleich sein. |
| Division durch 0 | wie der Fehlerpfad |
| Zeitüberschreitung | kein Urteil: `UNPROVEN` |

## 5. Nachweisart

| Ergebnis | Bedingung |
|---|---|
| `FAIL` | eine Eingabe mit abweichender Beobachtung |
| `EXHAUSTIVE` | jede Eingabe der endlichen Domäne ausgeführt und verglichen |
| `TESTED` | ausgewählte Eingaben ohne Abweichung |

Ein Vergleich ergibt nie `STATIC_PROOF`.
`EXHAUSTIVE` gilt nur für die genannte Domäne und das genannte Ziel.
Modulvariablen zählen zum Zustand. Die Aufrufreihenfolge ist fest und steht im Ergebnis.
Liest eine Funktion veränderliche Modulvariablen, gilt das Ergebnis höchstens als `TESTED`.
