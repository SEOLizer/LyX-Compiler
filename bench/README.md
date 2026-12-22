# bench — Benchmark-System für lyxc

Umsetzung von „Lyxc messen und vergleichen“ (Konzept 1.0, Entwurf 22.12.2026), erster Schnitt.

    make bench-doctor LYXC=./lyxc            # Umgebung und Compiler prüfen
    make bench-list
    make bench LYXC=./lyxc                   # Schnelllauf, nur Absolutwerte (EXPLORATORY)
    make bench LYXC=./lyxc BASE=./alt PROFILE=release   # A/B-Vergleich
    make bench-report RUN=bench/ergebnisse/<run-id>      # Integrität prüfen, offline neu auswerten

Exit-Codes: 0 ok, 2 ungültig, 3 unvollständig, 4 instabil, 5 Regression.
`quick` und `ci` liefern nie eine Freigabe, nur den Status EXPLORATORY.

Fälle: `rt.array.u32` (Laufzeit, Kern im Prozess gemessen) und `build.net.1s` (Funktionsnetz 2000/20/200 aus tools/gen_bench_netz.py,
frischer Build je Probe, Erzeugnis gegen tools/bench_netz_ref.py geprüft; zusätzlich CPU-Zeit und Spitzen-RSS je Probe).

Umgesetzt: Runner, Statistik (Median der Paarquotienten, Ordnungsstatistik-Intervall,
Entscheidungstabelle), Fall `rt.array.u32` mit unabhängigem Orakel (Vollvergleich).
Abweichung vom Konzept: Eingabe wird aus `i * 2654435761` erzeugt statt aus einer
Binärdatei (Orakel rechnet dieselbe Formel).

Noch offen: A/A-Historie und Maschinenqualifizierung (§7.3), perf-Zähler, Störkriterien,
Fall build.self, zweite Serie für die Freigabe, HTML-Bericht.
