# Quellen und Entscheidungen

## Verwendete Quellen

| Quelle | Verwendung |
|---|---|
| KTD-Wiki, 7 Seiten, Version 0.2 (siehe `ktd-specification.md`) | maßgebliche Regelquelle |
| Claude-Code-Skills (Frontmatter `name`, `description`, `allowed-tools`) | Aufbau von `SKILL.md`; installierte Version 2.1.349 |
| Quellenliste des KTD-Wikis (Q1 bis Q10) | Hintergrund, nicht als Regeln übernommen |

Die Quellen Q1 bis Q10 sind: ASD-STE100, DIN 8581-1, ISO 24495-1, tekom, Kuhn (2014),
IEC/IEEE 82079-1 sowie vier Studien zu kontrollierten Sprachen (Chervak/Drury/Ouellette 1996,
Eckert 1997, Wang/Friginal, Díaz-Galán). Die Studien zeigen gemischte Ergebnisse.
Daraus folgt: Satzlänge und Wortlisten sind Prüfmittel mit Grenzen.
Diese Quellen wurden nicht erneut ausgewertet. Es wurden keine Regeln aus ihnen übernommen.

## Entscheidungen

1. **Regelquelle:** nur das KTD-Wiki 0.2. Fremde Regelwerke (tekom, ASD-STE100) sind keine KTD-Regeln.
2. **Python:** Spezifikation 7.1 empfiehlt Python für den Prototyp. Der Prüfer nutzt nur die Standardbibliothek.
   Er hat keinen deutschen Parser. Deshalb sind Passiv, Nebensätze und Bezüge heuristisch.
3. **Wörterbuch:** Der Startwortschatz (92 Einträge) ist laut Quelle ein Vorschlag ohne Freigabe.
   Treffer sind daher höchstens Warnung oder Hinweis, nie Fehler.
   Die Kennungen `TERM-nnnn` vergibt der Skill selbst. Sie sind keine offiziellen KTD-Kennungen.
4. **Fehler:** Der Prüfer meldet nur einen Fehler, wenn ein geschützter Inhalt zwischen Original
   und Überarbeitung abweicht (KTD-115). Alles andere bestätigt ein Mensch.
5. **Hooks:** Es gibt keinen Hook. Ein Hook bei jeder Dateiänderung würde bei kleinen Codeänderungen stören.
   Die Aktivierung läuft über die Skill-Beschreibung und die Anweisung in `CLAUDE.md`.
6. **Ablage:** Der Skill liegt in `.claude/skills/technical-documentation/`.
   `.gitignore` gibt genau diesen Ordner frei. Andere lokale Skills bleiben ignoriert.
