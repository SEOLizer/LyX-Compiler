# Abschlussarbeiten zu Compilerbau, schnellem Maschinencode und deterministischer Programmierung

**Stand: 22. Oktober 2026**

## Recherchierte Arbeiten

### Bachelorarbeiten

**Noah Doersing, _Kernel Language to LLVM Compiler_ (Universität Tübingen, Bachelorarbeit, 2017).** Implementiert einen Compiler für eine kleine imperative Sprache, der LLVM-IR erzeugt und optional Laufzeitinstrumentierung einfügt. Die Arbeit vergleicht den Compiler mit einem vorhandenen Interpreter und bespricht Performance, Codequalität und offene Optimierungsmöglichkeiten. Als Bachelorarbeit ist sie besonders geeignet, um den vollständigen Weg von Sprachkonstrukten bis zu einem nutzbaren LLVM-Backend an einem überschaubaren Projekt zu sehen; sie beansprucht nicht, globale Codeoptimalität zu lösen. [1]

**Einordnung:** Nützlich als Einstieg und Implementierungsbeispiel für Frontend, IR-Abbildung, Laufzeitinstrumentierung und Benchmarkvergleich. Für Aussagen über „optimalen“ Assembler ist sie nicht der zentrale Beleg.

### Masterarbeiten

**Johan Fänge, _A Tracing JIT Compiler for Erlang using LLVM_ (Lund University, Masterarbeit, 2015).** Die Arbeit ergänzt die Erlang-VM um einen Trace-JIT: Häufig ausgeführte Schleifen werden aufgezeichnet, nach LLVM-IR übersetzt und nativ optimiert. In Mikrobenchmarks sank die Ausführungszeit laut Abstract um bis zu 75 Prozent. Zugleich benennt die Arbeit einen wichtigen Preis: Eine belastbare industrielle Implementierung würde erhebliche Eingriffe in die Laufzeitumgebung erfordern. Der Spitzenwert bezieht sich auf ausgewählte Mikrobenchmarks, nicht auf beliebige Erlang-Programme. [2]

**Alexander James Root, _Optimizing Vector Instruction Selection for Digital Signal Processing_ (MIT, Master of Engineering, 2022).** Entwickelt eine semantikbasierte Vektor-IR und Syntheseverfahren für ARM Neon. Auf elf realen Benchmarks berichtet die Arbeit bis zu 65 Prozent schnellere Laufzeit und im geometrischen Mittel 12 Prozent gegenüber den verglichenen Halide-/LLVM-Selektoren. Die zentrale Idee: Eine IR, die Bedeutung und Vektoreigenschaften ausdrückt, kann Fusionsinstruktionen und Umformungen finden, die starres Syntax-Pattern-Matching übersieht. [3]

**Connor Jan Goldberg, _The Design of a Custom 32-bit RISC CPU and LLVM Compiler Backend_ (Rochester Institute of Technology, Masterprojekt, 2017).** Verbindet den Entwurf einer RISC-CPU in Verilog mit einem LLVM-Backend, das darauf ausführbaren Code erzeugt. Die Arbeit validiert die generierten Programme durch Simulation der CPU und beschreibt unter anderem Instruktionsauswahl, Scheduling, Registerallokation und Codeemission. Das ist ein nützliches End-to-End-Beispiel für die wechselseitige Abhängigkeit von ISA-Entwurf und Backend. [4]

### Doktorarbeiten

**David Ryan Koes, _Towards a More Principled Compiler: Register Allocation and Instruction Selection Revisited_ (Carnegie Mellon University, PhD, 2009).** Modelliert Registerallokation und Instruktionsauswahl explizit und entwickelt progressive Such-/Lösungsverfahren: Der Compiler kann zunächst schnell eine zulässige Lösung erzeugen und sie mit zusätzlicher Compilezeit verbessern. Für Instruktionsauswahl beschreibt die Arbeit einen nahezu optimalen linearen Algorithmus in einem ausdrucksstärkeren DAG-Modell. Die Arbeit zeigt außerdem, dass eine gute lokale Auswahl nicht losgelöst von Registerdruck und Zielarchitektur bewertet werden sollte. [5]

**Mark W. Stephenson, _Automating the Construction of Compiler Heuristics Using Machine Learning_ (MIT, PhD, 2006).** Untersucht lernbasierte Heuristiken für Hyperblock-Bildung, Registerallokation und Loop-Unrolling. Die Dissertation berichtet, dass erlernte Verfahren handgebaute Heuristiken in bestimmten Experimenten deutlich übertreffen konnten – in Einzelfällen bis zum Faktor drei. Daraus folgt nicht, dass ML pauschal bessere Compiler erzeugt; die Ergebnisse hängen von Trainingsdaten, Zielfunktion, Benchmarks und Generalisierung ab. Wichtig ist die methodische Trennung von Korrektheit und Optimierungspolitik: Die Korrektheit muss garantiert werden, während die Wahl zwischen mehreren korrekten Transformationen datengetrieben optimiert werden kann. [6]

**Aran Clauson, _Search-based Optimization for Compiler Machine-code Generation_ (University of Oregon, PhD, 2013).** Untersucht Suchverfahren für Instruction Scheduling. Das Scheduling-Problem ist unter praxisnahen Randbedingungen NP-vollständig; klassische Compiler nutzen deshalb schnelle Heuristiken wie List Scheduling. In den ausgewerteten Fällen erzeugten Suchverfahren oft kürzere Zeitpläne, benötigten aber mehr Compilezeit. Die Dissertation diskutiert explizit, wann dieser Aufwand für Offline-Kompilierung oder bestimmte JIT-Szenarien vertretbar ist. Kürzere Schedule-Länge ist dabei ein Leistungsindikator bzw. Modellmaß, kein universeller Nachweis schnellerer Ausführung auf jeder realen CPU. [7]

**Alexis Friedrich Engelke, _Optimizing Performance Using Dynamic Code Generation_ (TU München, Dr. rer. nat., 2021).** Entwickelt Rellume, das Maschinencode in optimierbares LLVM-IR hebt, sowie das dynamische Übersetzungs-/Instrumentierungsframework Instrew und die Spezialisierungsbibliothek BinOpt. Die Dissertation berichtet für SPEC CPU2017 deutlich geringeren Übersetzungs-Overhead als bei den verglichenen Systemen QEMU und Valgrind; bei ausgewählten Bildverarbeitungskernen werden durch dynamische Spezialisierung bis zu 67 Prozent Laufzeitgewinn angegeben. Die Ergebnisse zeigen, wie Laufzeitwissen Optimierungen ermöglicht, sind aber an die konkreten Benchmarks, Systeme und Kosten der Instrumentierung gebunden. [8]

**Joseph Devietti, _Deterministic Execution for Arbitrary Multithreaded Programs_ (University of Washington, PhD, 2012).** Untersucht deterministische Ausführung allgemeiner paralleler Programme, unter anderem mit DMP, RCDC und MELD. Der Ansatz macht parallele Abläufe reproduzierbarer, indem Ausführungsreihenfolgen bzw. Kommunikation kontrolliert werden. Die Arbeit beleuchtet den zentralen Zielkonflikt: Determinismus kann Debugging und Reproduktion erleichtern, während Synchronisation, Pufferung oder Serialisierung Leistung kosten können. [9]

**Gus Henry Smith, _Generation of Compiler Backends from Formal Models of Hardware_ (University of Washington, PhD, 2024).** Argumentiert für automatisch aus formalen Hardwaremodellen erzeugte Compiler-Backends. Fallstudien zu Glenside und Lakeroad nutzen unter anderem Equality Saturation, formales Schließen und Programmsynthese. Die Dissertation verbindet bessere Optimierungsmöglichkeiten mit stärkeren Korrektheitsargumenten und geringerem manuellen Backend-Aufwand. Ihr Gegenstand umfasst auch Beschleuniger und FPGAs; die Ergebnisse sind daher nicht einfach als unmittelbar gemessener Laufzeitgewinn für Standard-CPUs zu lesen. [10]

## Was „optimal“ in diesem Gebiet bedeutet

„Optimaler Assemblercode“ ist ohne Zielfunktion keine eindeutige Aussage. Gemeint sein können minimale Codegröße, minimale dynamische Instruktionszahl, minimale Latenz, maximaler Durchsatz, Energieeffizienz oder ein gewichteter Kompromiss. Diese Ziele können kollidieren: Eine stärker entrollte Schleife kann beispielsweise weniger Sprünge und mehr Parallelität haben, aber größere Instruktions- und Cache-Fußabdrücke erzeugen. Zudem hängt die tatsächliche Geschwindigkeit von Mikroarchitektur, Speicherhierarchie, Eingabedaten und Laufzeitverhalten ab.

Auch die globale Optimierung ist durch kombinatorische Schwierigkeit begrenzt. Scheduling und andere Backend-Probleme sind in allgemeinen Modellen NP-schwer bzw. NP-vollständig. Daher sind reale Compiler meist Kombinationen aus exakten lokalen Regeln, heuristischen Verfahren, Profilen und begrenzter Suche – nicht universelle Beweise, dass der erzeugte Maschinencode global optimal ist. [5] [7]

## Abgeleitete Erkenntnisse für den Compilerbau

1. **Optimierungsziel und Kostenmodell zuerst festlegen.** Ein Compiler muss benennen, ob er Compilezeit, Laufzeit, Codegröße, Energie oder eine Kombination optimiert. Für schnellere Ausführung zählen Messungen auf repräsentativen Workloads; Instruktionszahl und Schedule-Länge sind nützliche, aber unvollständige Stellvertreter. [5] [7]

2. **Die IR muss die relevanten Semantiken ausdrücken.** Wenn eine Zwischenrepräsentation wichtige Vektor-, Typ-, Alias-, Bereichs- oder Hardwareeigenschaften verliert, können spätere Phasen passende Instruktionen und legale Umformungen nicht zuverlässig erkennen. Die Root-Arbeit illustriert, wie eine höherwertige Vektor-IR semantisches Matching ermöglicht; Smith zeigt den Wert formaler Zielmodelle für spezialisierte Hardware. [3] [10]

3. **Backend-Entscheidungen gemeinsam betrachten.** Instruktionsauswahl, Scheduling und Registerallokation beeinflussen einander. Eine lokal billige Instruktion kann mehr Registerdruck erzeugen; ein längerer Schedule kann Speicherzugriffe oder Spill-Code nach sich ziehen. Bewertet werden sollte daher mindestens der gemeinsam resultierende Maschinencode, möglichst einschließlich Laufzeitmessung. [5] [7]

4. **Compilezeit als einstellbares Budget behandeln.** Für JITs kann eine teure Suche länger kosten, als sie später einspart. Progressive Verfahren bieten einen praktikablen Kompromiss: früh eine korrekte, brauchbare Fassung erzeugen und bei mehr Zeit weiter verbessern. Suchbasierte Verfahren sind besonders plausibel für Offline-Kompilierung, Hotspots oder wiederverwendbare Codekerne. [5] [7]

5. **Heuristikqualität systematisch messen statt intuitiv abstimmen.** Compilerheuristiken sollten anhand reproduzierbarer Benchmarks, klarer Zielfunktionen und unabhängiger Validierung trainiert und verglichen werden. ML kann Interaktionen finden, ersetzt aber weder Korrektheitsbeweise noch repräsentative Tests. [6]

6. **Dynamische Optimierung nur dort einsetzen, wo Profilwissen den Aufwand amortisiert.** JIT und Laufzeitspezialisierung können konkrete Typen, Werte oder häufige Pfade ausnutzen. Dafür entstehen Profilierungs-, Übersetzungs-, Codecache- und Deoptimierungskosten. Entscheidungen sollten deshalb Hotness und Amortisationszeit berücksichtigen. [2] [8]

7. **Determinismus als explizite Eigenschaft spezifizieren.** „Deterministisch“ kann bedeuten, dass dasselbe Programm bei denselben Eingaben dieselben beobachtbaren Ergebnisse liefert, dass parallele Abläufe reproduzierbar sind oder dass Builds bitidentische Artefakte erzeugen. Das sind verschiedene Eigenschaften. Der Compiler kann deterministische Programmsemantik unterstützen, aber Laufzeitplanung, Threads, undefiniertes Verhalten, Zufallsquellen, I/O und Umgebungsabhängigkeiten müssen ebenfalls berücksichtigt werden. CoreDet etwa kontrolliert Interthread-Kommunikation durch Compilerinstrumentierung und Runtime; daraus folgen Kosten- und Skalierungsabwägungen. [9] [11]

8. **Korrektheit unabhängig von Profitabilität absichern.** Eine Transformation muss zunächst Semantik erhalten. Erst danach sollte eine Kostenheuristik entscheiden, ob sie sich lohnt. Formale Maschinenmodelle, verifizierte Rewrite-Regeln, Differentialtests und Benchmark-Gates ergänzen sich; kein einzelner Performance-Benchmark beweist Korrektheit. [6] [10]

9. **Spätphasenoptimierung kann nützlich sein, aber Informationsverlust begrenzt sie.** Optimierung auf bereits gelinktem oder niedrigem Maschinencode kann architekturabhängige Chancen nutzen, die früher nicht verfügbar waren. Gleichzeitig fehlen dabei oft Typ-, Alias- oder Kontrollflussinformationen. Ein eigener Maschinencode-Pass ist daher Ergänzung, kein Ersatz für hochwertige frühere IR-Optimierung. [12]

10. **Ergebnisse nur mit Kontext übertragen.** Prozentwerte aus Abstracts sind an Benchmarks, Baselines, Zielarchitektur und Messprotokoll gebunden. Spitzenwerte wie „bis zu 65 %“ oder „bis zu 75 %“ sollte man zusammen mit Mittelwerten und Workload-Beschreibung berichten; sie sind keine Vorhersage für beliebige Programme. [2] [3] [8]

## Kurzfazit

Die Arbeiten sprechen nicht für einen einzelnen „magischen“ Optimierer, sondern für eine Compilerarchitektur, die präzise Semantik und Zielhardwaremodelle bewahrt, mehrere Backend-Phasen gemeinsam bewertet und Such-/Lernverfahren mit einem klaren Compilezeitbudget verbindet. Für wirklich schnelle Ausführung sind repräsentative Profil- und Laufzeitmessungen unverzichtbar. Determinismus ist dabei eine zusätzliche, separat zu spezifizierende Eigenschaft, deren Nutzen für Reproduzierbarkeit und Debugging gegen Synchronisations- und Instrumentierungskosten abgewogen werden muss.

## Referenzen

[1]: https://db.cs.uni-tuebingen.de/theses/2017/noah-doersing/thesis-doersing-2017.pdf "Kernel Language to LLVM Compiler"
[2]: https://lup.lub.lu.se/luur/download?func=downloadFile&recordOId=5470892&fileOId=5470933 "A Tracing JIT Compiler for Erlang using LLVM"
[3]: https://dspace.mit.edu/bitstream/handle/1721.1/144935/Root-aroot222-meng-eecs-2022-thesis.pdf?sequence=1&isAllowed=y "Optimizing Vector Instruction Selection for Digital Signal Processing"
[4]: https://repository.rit.edu/cgi/viewcontent.cgi?article=10699&context=theses "The Design of a Custom 32-bit RISC CPU and LLVM Compiler Backend"
[5]: https://www.cs.cmu.edu/~dkoes/research/dkoes_thesis.pdf "Towards a More Principled Compiler: Register Allocation and Instruction Selection Revisited"
[6]: https://commit.csail.mit.edu/papers/2006/stephenson_phdthesis.pdf "Automating the Construction of Compiler Heuristics Using Machine Learning"
[7]: https://www.cs.uoregon.edu/Reports/PHD-201309-Clauson.pdf "Search-based Optimization for Compiler Machine-code Generation"
[8]: https://d-nb.info/1249398673/34 "Optimizing Performance Using Dynamic Code Generation"
[9]: https://homes.cs.washington.edu/~djg/theses/devietti-dissertation.pdf "Deterministic Execution for Arbitrary Multithreaded Programs"
[10]: https://digital.lib.washington.edu/researchworks/bitstreams/7081ea4a-ae6e-429a-86b1-0c5936138544/download "Generation of Compiler Backends from Formal Models of Hardware"
[11]: https://llvm.org/pubs/2010-04-ASPLOS-DeterministicCompiler.pdf "CoreDet: A Compiler and Runtime System for Deterministic Multithreaded Execution"
[12]: https://www.clintgoss.com/mco/ "Machine Code Optimization"
