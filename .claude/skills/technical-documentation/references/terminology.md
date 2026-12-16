# Terminologie

## Quellen

- `terminology.json`: Startwortschatz der KTD-Spezifikation 0.2, Kapitel 5.2, maschinenlesbar (92 Einträge).
  Erzeugt von `scripts/build_rules.py` aus `references/source/woerterbuch.dokuwiki.txt`.
- Der Startwortschatz ist ein **Vorschlag ohne fachliche Freigabe**. Alternativen sind „prüfbedürftig“, nicht „verboten“.
- Eigennamen des Projekts (`protected_names`): Lyx, lyxc, LyxOS, aurum, Claude Code, KTD.
  Sie bleiben in jedem Text unverändert.

## Datenmodell (Kapitel 5.1)

Je Eintrag: stabile Kennung (`id`), Konzept, bevorzugte Benennung, Fachgebiet (`kind`),
Status, Alternativen mit Status und Kontext, Begründung (`review`), Version.
Zulässige Status: freigegeben, bevorzugt, bedingt, veraltet, gesperrt, unbekannt.
Der Prüfer erzeugt nur für „gesperrt“ eine Warnung (KTD-106). Für alle anderen Alternativen erzeugt er einen Hinweis.

## Eigenes Projektwörterbuch

Wenn ein Projekt freigegebene Begriffe festlegt, lege sie als JSON im gleichen Format ab.
Der Prüfer lädt sie mit `--terminology DATEI`. Prüfe die Datei vorher:

```bash
python3 -I .claude/skills/technical-documentation/scripts/check_documentation.py dictionary validate DATEI
```

Regeln für die Pflege:

- Ändere freigegebene Begriffe nicht allein im ganzen Projekt (KTD-110).
- Prüfe vor einer Massenersetzung, wo der Begriff vorkommt: in Code, Zitaten, Produktnamen und Meldungen.
  Ersetze nur Fließtext. Zähle die Treffer vor und nach der Ersetzung.
- Behandle unbekannte Wörter als Prüffälle (KTD-104). Der Prüfer kennt keine Wortliste des Deutschen.
  Er kann sie deshalb nicht erkennen. Prüfe sie von Hand.
- Versioniere Änderungen mit Begründung (KTD-108).

## Grenzen des Prüfers

- Er erkennt Alternativen nur als Wortanfang oder Wortform. Getrennte Verben („loggen Sie sich ein“) erkennt er nicht.
- Er kennt keine Bedeutungen. „Link“ und „Recht“ sind zu allgemein und werden nicht gemeldet.
- Mehrdeutige Wörter meldet er nur bei „Schlüssel“, „Instanz“ und beim gemeinsamen Vorkommen von „Anschluss“ und „Port“.
