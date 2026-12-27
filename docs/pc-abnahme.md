# Performance Contracts: Abnahmematrix

Zuordnung der Zeilen aus Konzept 13.1 zu Tests (#3746). Harte Zyklengrenzen sind nicht Teil der Matrix (#3747, #3748 sind nicht geplant).

| Fall | Test | Stand |
|---|---|---|
| Grenzwerte exakt erreicht | `pc_bilanz_3732`, `pc_daten_3735`, `pc_heap_3749` | geprüft; ohne Zyklen |
| Ein Byte darüber | dieselben | geprüft; ohne Zyklen |
| Schätzung und Messung gegen harte Zyklengrenze | `pc_messen_3742`, `pc_abnahme_3746` | abgewiesen mit `LYX-PERF-004`, nie `PASS` |
| 32 Iterationen und unbekannter FFI | `pc_abnahme_3746` | `TARGET_UNKNOWN` |
| Nullbyte-Allokation nur im Fehlerpfad | `pc_bilanz_3732` | geprüft |
| Heap zweimal 80 Byte, Grenze 100 | `pc_heap_3749` | geprüft |
| Zwei Helfer nacheinander, Stapel | `pc_bilanz_3732` | geprüft; 224 B mit Eintrittsübergang |
| 100 Byte Code, 8192 Byte Konstanten | `pc_daten_3735` | geprüft |
| Geprüfter Überlauf bei umgruppierter Summe | `pc_varianten_3738` | geprüft |
| Restlängen um die Vektorbreite | `pc_varianten_3738` | geprüft |
| Nicht verfügbare ISA-Erweiterung | `pc_varianten_3738` | geprüft mit `qemu64`, falls vorhanden |
| Langsamer Fallback oder Erstinitialisierung | `pc_abnahme_3746` | geprüft für Heap (0, 100, 4096) und Stapel; harte Zeitgrenze fehlt |
| Zwei Verträge teilen einen Helfer | `pc_bilanz_3732`, `pc_gruppen_3743` | geprüft |
| Nachträglich eingefügtes Trampolin | `pc_bericht_3736` | geprüft |
| Zufällige Parallelreihenfolge | `pc_suche_3739`, `pc_gruppen_3743` | geprüft mit umgekehrter Startfolge |
| Suchlimit erreicht, kein Treffer | `pc_abnahme_3746` | geprüft |
| Geänderte Bibliothek, gleicher Funktionsname | `pc_bericht_3736`, `pc_cache_3744` | geprüft |
| Fehlendes Messgerät beim Cross-Build | `pc_messen_3742`, `pc_matrix_3745` | geprüft: `TARGET_UNKNOWN` mit Messauftrag (x86-64, AArch64, RISC-V); ohne Auftrag und Messung bricht das Fremdziel mit `LYX-PERF-001` ab |
| Messung über einer geglaubten Schranke | `pc_messen_3742` | geprüft für Stapel und Heapgrenze 0, mit Archiv des Gegenbeispiels; andere Grenzen haben keine vergleichbare Beobachtung |

Die Tests liegen in `tests/` als `<name>_test.sh`.

## Kennzahlen (Konzept 13.2)

Gemessen mit `tools/perf_kennzahlen.sh ./lyxc 2 7` an `xor_groesse.lyx` und `xor_mess.lyx`.
Rechner: Intel i5-8250U, Linux x86-64, Last etwa 5,3. Buildzeiten sind Mittel aus sieben Läufen.

| Kennzahl | Wert |
|---|---|
| Buildzeit ohne Attribut | 14 ms |
| Buildzeit mit Prüfung, ohne Suche | 14 ms |
| Buildzeit mit Suche, Cache leer | 27 ms |
| Buildzeit mit Suche, Cache warm | 15 ms |
| Erzeugte Kandidaten | 5 |
| Imagegröße | 8779 Byte |
| Verpflichtungen ohne `PASS` | 0 von 1 |
| Gewinnerwechsel in fünf Messrunden | 3 von 4 Übergängen (`unroll2`, `unroll2`, `normal`, `scalar`, `normal`) |
| p99 gewählt durch p99 schnellster Kandidat, bewertet in der jeweils nächsten Runde | 1,000; 1,323; 1,040; 1,035 |

Der Gewinner wechselt, weil die Messwerte der Kandidaten im Rauschen liegen.
Für gleiche Ergebnisse bei gleichen Eingaben verwenden Sie dieselbe Ergebnisdatei.
